// SPDX-License-Identifier: GPL-3.0-or-later
// Monaco GP for MiSTer: everything between hps_io and the video and audio
// outputs. The clock enables, the downloads (PROMs, core_mod, DIP switches,
// the NVRAM file) and the upload (the NVRAM file), the reset, the controls and the wheel, and the game (monacogp_game.v).
// Arcade-MonacoGP.sv (emu) connects it to hps_io, the PLL, arcade_video,
// screen_rotate and the audio; tests/tb_mister_inputs.v drives it directly.
module monacogp_top(
    input             clk,          // 42.954545 MHz
    input             clk_snd,      // 48 MHz, the sound board's (monacogp_sound.v)
    input             reset,        // reset request: button, OSD, PLL not locked

    // hps_io downloads and uploads
    input             ioctl_download,
    input             ioctl_upload,
    input      [15:0] ioctl_index,
    input             ioctl_wr,
    input      [26:0] ioctl_addr,
    input      [ 7:0] ioctl_dout,
    output     [ 7:0] ioctl_din,
    output reg [ 6:0] core_mod = 7'd0,  // the MRA's <rom index="1">

    // controls, as hps_io gives them
    input      [31:0] joystick_0,
    input      [15:0] joystick_l_analog_0,
    input      [15:0] joystick_r_analog_0,
    input      [ 7:0] joystick_rt_analog_0,
    input      [ 8:0] spinner_0,
    input      [24:0] ps2_mouse,

    // OSD
    input             flip,         // Flip screen
    input             hide_score,   // Show Score & Time: Off
    input             hide_gear,    // Show Gear: Off
    input             back_speaker, // Back speaker: Right channel
    input             r109,         // Passing car R109: 1 = 3.3K, 0 = .33K (drawn)
    input      [ 2:0] wheel_speed,  // Wheel speed (monacogp_wheel.v)

    // picture and sound
    output            pxl_cen,
    output     [ 3:0] red, green, blue,
    output            LHBL, LVBL, HS, VS,
    output signed [15:0] snd_left, snd_right
);

wire pxl2_cen, board_cen;
monacogp_cen u_cen(
	.clk      ( clk       ),
	.pxl_cen  ( pxl_cen   ),
	.pxl2_cen ( pxl2_cen  ),
	.board_cen( board_cen )
);

///////// Downloads /////////
// Index 0: the 8800-byte PROM image, the 20 PROMs in the MRA's part order.
// Index 1: core_mod (the MRA's <rom index="1">), the first byte's low seven
// bits. Index 2: the high scores' NVRAM file, 514 bytes (MRA <nvram>), which
// is also the only file uploaded. Index 254: the DIP switches, a byte at a
// time from address 0.

wire rom_dl = ioctl_download && ioctl_index == 16'd0;
wire nv_dl  = ioctl_download && ioctl_index == 16'd2;
wire nv_ul  = ioctl_upload;

reg  [7:0] dsw[2];
initial begin dsw[0] = 8'd0; dsw[1] = 8'd0; end
wire [15:0] dipsw = {dsw[1], dsw[0]};

always @(posedge clk) begin
	if (ioctl_wr && ioctl_download && ioctl_index == 16'd1 && ioctl_addr == 0)
		core_mod <= ioctl_dout[6:0];
	if (ioctl_wr && ioctl_download && ioctl_index == 16'd254 && !ioctl_addr[24:1])
		dsw[ioctl_addr[0]] <= ioctl_dout;
end

// Each PROM byte, registered once: its address, data and a write strobe
reg  [21:0] prog_addr = 22'd0;
reg   [7:0] prog_data = 8'd0;
reg         prom_we = 1'b0;
always @(posedge clk) begin
	prom_we <= rom_dl && ioctl_wr;
	if (rom_dl && ioctl_wr) begin
		prog_addr <= ioctl_addr[21:0];
		prog_data <= ioctl_dout;
	end
end

///////// Reset /////////
// The reset button, OSD Reset, the PLL and the PROM download hold the game in
// reset; it is released four pixels and then eight clocks after the cause
// ends.

reg [3:0] rst_pxl = 4'hF;
reg [7:0] rst_cnt = 8'hFF;
reg       game_rst = 1'b1;
wire      rst_req = reset | rom_dl;
always @(posedge clk) begin
	if (rst_req)       rst_pxl <= 4'hF;
	else if (pxl_cen)  rst_pxl <= rst_pxl >> 1;
	if (rst_pxl[0]) begin
		rst_cnt  <= 8'hFF;
		game_rst <= 1'b1;
	end else if (rst_cnt[0]) begin
		rst_cnt  <= rst_cnt >> 1;
		game_rst <= 1'b1;
	end else begin
		game_rst <= 1'b0;
	end
end

///////// Controls /////////
// MiSTer's joystick bits (CONF_STR's J1): 0 right, 1 left, 2 down, 3 up,
// 4 Accelerate, 5 Gear, 6 Start, 7 Coin, 8 Scoreboard. The game takes them
// active low (its joy_n[6] is Scoreboard). The analog pedal is the right stick's Y axis or the right
// trigger. The left stick's X axis steers (monacogp_wheel.v).
//
// While the analog pedal is in use (the trigger past 8 of 255, or the stick
// pushed up past a quarter), the Accelerate button is ignored. Main_MiSTer
// can map the trigger to Accelerate too, as a button, and the button floors
// the pedal; with this the trigger stays analog however it is mapped.
// Accelerate on another button still floors the pedal while the trigger and
// the stick are left alone.

wire       pedal_t_on = joystick_rt_analog_0 >= 8'd8;
wire       pedal_y_on = joystick_r_analog_0[15] && joystick_r_analog_0[15:8] <= 8'hE0;
wire       acc_masked = joystick_0[4] & ~(pedal_t_on | pedal_y_on);
wire [6:0] joy_n = ~{joystick_0[8], joystick_0[5], acc_masked, joystick_0[3:0]};

// One clock per picture line, for the wheel
reg lhbl_l = 1'b0;
always @(posedge clk) lhbl_l <= LHBL;

wire [1:0] wheel;
monacogp_wheel u_wheel(
	.clk       ( clk               ),
	.reset     ( game_rst          ),
	.line      ( LHBL & ~lhbl_l    ),
	.speed     ( wheel_speed       ),
	.left      ( joystick_0[1]     ),
	.right     ( joystick_0[0]     ),
	.stick_x   ( joystick_l_analog_0[7:0] ),
	.spinner   ( spinner_0         ),
	.ps2_mouse ( ps2_mouse         ),
	.ab        ( wheel             )
);

///////// The game /////////

monacogp_game u_game(
	.clk          ( clk                 ),
	.rst          ( game_rst            ),
	.clk_snd      ( clk_snd             ),
	.pxl_cen      ( pxl_cen             ),
	.board_cen    ( board_cen           ),
	.prog_addr    ( prog_addr           ),
	.prog_data    ( prog_data           ),
	.prom_we      ( prom_we             ),
	.nv_active    ( nv_dl | nv_ul       ),
	.nv_addr      ( ioctl_addr[9:0]     ),
	.nv_dout      ( ioctl_dout          ),
	.nv_wr        ( ioctl_wr & nv_dl & ~|ioctl_addr[26:10] ),
	.nv_din       ( ioctl_din           ),
	.joy_n        ( joy_n               ),
	.start_n      ( ~joystick_0[6]      ),
	.coin_n       ( ~joystick_0[7]      ),
	.pedal_y      ( joystick_r_analog_0[15:8] ),
	.pedal_t      ( joystick_rt_analog_0 ),
	.wheel_a      ( wheel[1]            ),
	.wheel_b      ( wheel[0]            ),
	.dipsw        ( dipsw               ),
	.show_score   ( ~hide_score         ),
	.show_gear    ( ~hide_gear          ),
	.back_speaker ( back_speaker        ),
	.r109         ( r109                ),
	.flip         ( flip                ),
	.red          ( red                 ),
	.green        ( green               ),
	.blue         ( blue                ),
	.LHBL         ( LHBL                ),
	.LVBL         ( LVBL                ),
	.HS           ( HS                  ),
	.VS           ( VS                  ),
	.snd_left     ( snd_left            ),
	.snd_right    ( snd_right           )
);

endmodule
