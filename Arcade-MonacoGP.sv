// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  Monaco GP (Sega, 1979) and Pro Monaco GP for MiSTer, on Template_MiSTer.
//
//  The boards are the sheet modules in cores/monacogp/hdl, unchanged,
//  connected in rtl/monacogp_game.v. This file is Template_MiSTer's emu:
//  hps_io and the OSD, the PLL, arcade_video, screen_rotate and the audio.
//  Only MiSTer-devel code is used around the game: Template_MiSTer's sys/,
//  unchanged, and the spinner module of the MCR cores (rtl/mister-devel/).
//
//  This program is free software: you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation, either version 3 of the License, or (at your option)
//  any later version. Template_MiSTer's sys/ keeps its own licence (GPL-2.0
//  or later).
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

///////// Ports this core does not use /////////

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;

assign VGA_F1 = 0;
assign VGA_SCALER  = 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;
assign FB_FORCE_BLANK = 0;

assign LED_DISK  = 0;
assign LED_POWER = 0;
assign BUTTONS   = 0;

///////// OSD /////////
// Status bits: 1 Flip screen, 2 Rotate screen, 13 Show Score & Time, 14 Show
// Gear, 18 Back speaker, 19 Passing car R109 (0 = 3.3K, the default), 34:32
// Wheel speed (0 = Normal, then +1..+3, -4..-1). The DIP page
// comes from the MRA's <switches> (ioctl index 254).

wire [1:0] ar = status[122:121];

`include "build_id.v"
localparam CONF_STR = {
	"A.MONACOGP;;",
	"-;",
	"O[122:121],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"O[1],Flip screen,Off,On;",
	"H0O[2],Rotate screen,Yes,No;",
	"O[5:3],Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"-;",
	"P1,Display;",
	"P1O[13],Show Score & Time,On,Off;",
	"P1O[14],Show Gear,On,Off;",
	"O[18],Back speaker,Off,Right channel;",
	"O[19],Passing car R109,3.3K,.33K (drawn);",
	"O[34:32],Wheel speed,Normal,+1,+2,+3,-4,-3,-2,-1;",
	"-;",
	"DIP;",
	"-;",
	"R[0],Reset;",
	"J1,Accelerate,Gear,Start,Coin,Scoreboard;",
	"jn,A,B,Start,Select,Y;",
	"V,v",`BUILD_DATE
};

wire         forced_scandoubler;
wire         direct_video;
wire   [1:0] buttons;
wire [127:0] status;
wire  [10:0] ps2_key;
wire  [24:0] ps2_mouse;
wire  [21:0] gamma_bus;

wire         ioctl_download;
wire         ioctl_upload;
wire  [15:0] ioctl_index;
wire         ioctl_wr;
wire  [26:0] ioctl_addr;
wire   [7:0] ioctl_dout;
wire   [7:0] ioctl_din;

wire  [31:0] joystick_0;
wire  [15:0] joystick_l_analog_0;
wire  [15:0] joystick_r_analog_0;
wire   [7:0] joystick_rt_analog_0;
wire   [8:0] spinner_0;

wire         video_rotated;
wire       pxl_cen, LHBL, LVBL, HS, VS;
wire [3:0] red, green, blue;
wire signed [15:0] snd_left, snd_right;
wire [6:0] core_mod;
wire         no_rotate = status[2] | direct_video;

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),
	.gamma_bus(gamma_bus),

	.forced_scandoubler(forced_scandoubler),
	.direct_video(direct_video),
	.video_rotated(video_rotated),

	.buttons(buttons),
	.status(status),
	.status_menumask({15'd0, ~core_mod[0]}),   // H0: Rotate screen, vertical games only

	.ioctl_download(ioctl_download),
	.ioctl_upload(ioctl_upload),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_upload_req(1'b0),   // the NVRAM file is saved from the OSD
	.ioctl_din(ioctl_din),
	.ioctl_wait(1'b0),

	.joystick_0(joystick_0),
	.joystick_l_analog_0(joystick_l_analog_0),
	.joystick_r_analog_0(joystick_r_analog_0),
	.joystick_rt_analog_0(joystick_rt_analog_0),
	.spinner_0(spinner_0),

	.ps2_key(ps2_key),
	.ps2_mouse(ps2_mouse)
);

///////// Clocks /////////
// The game: 42.954545 MHz (50 MHz x 189 / 220). The game's enables are made
// from it (rtl/monacogp_cen.v).
// The sound board: clk_snd, 48.000 MHz (50 MHz x 24 / 25) from its own PLL.
// Its modules step once every 100 clocks and are designed for 48 MHz
// (480,000 steps a second); on the game clock every pitch was 10.5 % low.
// The crossings are in rtl/monacogp_sound.v; Arcade-MonacoGP.sdc declares
// clk_snd asynchronous to the other clocks.

wire clk_sys, pll_locked;
pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_sys),
	.locked(pll_locked)
);

wire clk_snd, pll_snd_locked;
pll_snd pll_snd
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_snd),
	.locked(pll_snd_locked)
);


monacogp_top u_top(
	.clk                  ( clk_sys              ),
	.clk_snd              ( clk_snd              ),
	.reset                ( RESET | status[0] | buttons[1] | ~pll_locked | ~pll_snd_locked ),
	.ioctl_download       ( ioctl_download       ),
	.ioctl_upload         ( ioctl_upload         ),
	.ioctl_index          ( ioctl_index          ),
	.ioctl_wr             ( ioctl_wr             ),
	.ioctl_addr           ( ioctl_addr           ),
	.ioctl_dout           ( ioctl_dout           ),
	.ioctl_din            ( ioctl_din            ),
	.core_mod             ( core_mod             ),
	.joystick_0           ( joystick_0           ),
	.joystick_l_analog_0  ( joystick_l_analog_0  ),
	.joystick_r_analog_0  ( joystick_r_analog_0  ),
	.joystick_rt_analog_0 ( joystick_rt_analog_0 ),
	.spinner_0            ( spinner_0            ),
	.ps2_mouse            ( ps2_mouse            ),
	.flip                 ( status[1]            ),
	.hide_score           ( status[13]           ),
	.hide_gear            ( status[14]           ),
	.back_speaker         ( status[18]           ),
	.r109                 ( ~status[19]          ),
	.wheel_speed          ( status[34:32]        ),
	.pxl_cen              ( pxl_cen              ),
	.red                  ( red                  ),
	.green                ( green                ),
	.blue                 ( blue                 ),
	.LHBL                 ( LHBL                 ),
	.LVBL                 ( LVBL                 ),
	.HS                   ( HS                   ),
	.VS                   ( VS                   ),
	.snd_left             ( snd_left             ),
	.snd_right            ( snd_right            )
);

///////// Video /////////
// 360 x 240, 4 bits a colour. The cabinet's monitor is turned clockwise:
// MiSTer's frame buffer turns the picture for HDMI. With Flip screen On the
// game turns its own picture by 180 degrees, and screen_rotate turns the
// other way, so HDMI stays upright either way: the way MiSTer-devel's
// vertical cores do it (Arcade-Galaga: rotate_ccw = flip_screen, flip = 0).
// core_mod (MRA, 05): bit 0 vertical, bit 2 turn clockwise.

assign VIDEO_ARX = (!ar) ? (no_rotate ? 12'd4 : 12'd3) : (ar - 1'd1);
assign VIDEO_ARY = (!ar) ? (no_rotate ? 12'd3 : 12'd4) : 12'd0;

wire [2:0] fx = status[5:3];

arcade_video #(.WIDTH(360), .DW(12)) arcade_video
(
	.*,
	.clk_video ( clk_sys    ),
	.ce_pix    ( pxl_cen    ),
	.RGB_in    ( {red, green, blue} ),
	.HBlank    ( ~LHBL      ),
	.VBlank    ( ~LVBL      ),
	.HSync     ( HS         ),
	.VSync     ( VS         )
);

screen_rotate screen_rotate
(
	.*,
	.rotate_ccw ( ~status[1] ^ core_mod[2] ),
	.no_rotate  ( ~core_mod[0] | no_rotate ),
	.flip       ( 1'b0      )
);

///////// Audio /////////
// Signed 16-bit stereo

assign AUDIO_S   = 1'b1;
assign AUDIO_L   = snd_left;
assign AUDIO_R   = snd_right;
assign AUDIO_MIX = 2'd0;

assign LED_USER = ioctl_download | ioctl_upload;

endmodule
