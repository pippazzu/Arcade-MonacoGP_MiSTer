// SPDX-License-Identifier: GPL-3.0-or-later
// Monaco GP for MiSTer: the sound board (monacogp_snd_board.v and its sheet
// modules, unchanged) on its own 48 MHz clock, and the crossings into it.
//
// The sound board's modules step their analog models once every 100 clocks
// and are designed for 48 MHz: 480,000 model steps a second, 48 kHz samples
// (docs/SOUND_LOGIC.md, "The model step"). The game runs at 42.954545 MHz;
// clocked from it, every pitch was 10.5 % low and every time 11.7 % long. A
// step needs 97 clocks (D-3 and the mixer one after the other), so a 480 kHz
// enable from the game clock (89.5 clocks a step) cannot carry it: the board
// gets its own clock, clk_snd, from a second PLL (rtl/pll_snd), 48.000 MHz
// from the 50 MHz reference.
//
// Crossings, clk -> clk_snd (Arcade-MonacoGP.sdc declares clk_snd
// asynchronous to every other clock):
// - The game boards' pads and the board's switches are registered once on
//   clk, so nothing combinational reaches the other clock, then pass two
//   registers on clk_snd. The shortest pulse on a pad is one pixel, six game
//   clocks (140 ns), so every pulse is seen.
// - S-ACCE (4 bits) and R109 (2 bits) are values of several bits: a value is
//   taken only when two consecutive clk_snd samples agree, as sys/audio_out
//   does with the samples, so a value with some bits old and some new is
//   never used.
// - The reset is asserted at once and released on clk_snd.
// - D-5's PROM is written on clk (the download, while the game is held in
//   reset) and read on clk_snd (rtl/monacogp_mem.v).
// The samples leave on clk_snd; sys/audio_out takes them into its own clock
// (two registers and the same agreement check).
module monacogp_sound(
    input             clk,          // the game's clock (42.954545 MHz)
    input             rst,          // the game's reset, a register on clk
    input             clk_snd,      // 48 MHz, the sound board's clock

    // the game boards' pads and the board's switches, on clk
    input       [3:0] acce,
    input             s_acc1_n, coin_in_n, game_n, shift, nonroad_slip_n, slip_n,
    input             excp, f_sound_n, rescue_cp_n, hiscore_n, mute_in,
    input             explo_loud, back_mix,
    input       [1:0] r109,

    // D-5's PROM (prm40.ic21), read on clk_snd with one clock of latency
    output      [4:0] prom_addr_d5,
    input       [7:0] prom_data_d5,

    // SOUND OUT and BACK SOUND OUT, on clk_snd
    output signed [15:0] snd,
    output signed [15:0] snd_b
);
    // ---- clk: one register for everything that crosses
    reg  [12:0] src_b = 13'h1FFF;   // single lines
    reg  [ 3:0] src_a = 4'd0;       // S-ACCE
    reg  [ 1:0] src_r = 2'd0;       // R109
    always @(posedge clk) begin
        src_b <= {s_acc1_n, coin_in_n, game_n, shift, nonroad_slip_n, slip_n,
                  excp, f_sound_n, rescue_cp_n, hiscore_n, mute_in, explo_loud, back_mix};
        src_a <= acce;
        src_r <= r109;
    end

    // ---- clk_snd: two registers a line
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg  [18:0] s1 = {13'h1FFF, 4'd0, 2'd0};
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg  [18:0] s2 = {13'h1FFF, 4'd0, 2'd0};
    reg  [ 5:0] s3 = 6'd0;
    reg  [ 3:0] acce_s = 4'd0;
    reg  [ 1:0] r109_s = 2'd0;
    always @(posedge clk_snd) begin
        s1 <= {src_b, src_a, src_r};
        s2 <= s1;
        // the values of several bits: taken when two samples agree
        s3 <= s2[5:0];
        if (s3[5:2] == s2[5:2]) acce_s <= s2[5:2];
        if (s3[1:0] == s2[1:0]) r109_s <= s2[1:0];
    end
    wire s_acc1_n_s, coin_in_n_s, game_n_s, shift_s, nonroad_slip_n_s, slip_n_s;
    wire excp_s, f_sound_n_s, rescue_cp_n_s, hiscore_n_s, mute_in_s, explo_loud_s, back_mix_s;
    assign {s_acc1_n_s, coin_in_n_s, game_n_s, shift_s, nonroad_slip_n_s, slip_n_s,
            excp_s, f_sound_n_s, rescue_cp_n_s, hiscore_n_s, mute_in_s, explo_loud_s,
            back_mix_s} = s2[18:6];

    // ---- the reset: asserted at once, released on clk_snd
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg  [1:0] rs = 2'b11;
    always @(posedge clk_snd or posedge rst)
        if (rst) rs <= 2'b11; else rs <= {rs[0], 1'b0};

    monacogp_snd_board u_board(
        .clk(clk_snd),.rst(rs[1]),.acce(acce_s),.s_acc1_n(s_acc1_n_s),.coin_in_n(coin_in_n_s),
        .game_n(game_n_s),.shift(shift_s),.nonroad_slip_n(nonroad_slip_n_s),.slip_n(slip_n_s),
        .excp(excp_s),.f_sound_n(f_sound_n_s),.rescue_cp_n(rescue_cp_n_s),
        .explo_loud(explo_loud_s),.back_mix(back_mix_s),.r109(r109_s),
        .hiscore_n(hiscore_n_s),.mute_in(mute_in_s),
        .prom_addr_d5(prom_addr_d5),.prom_data_d5(prom_data_d5),
        .snd(snd),.snd_b(snd_b),.sample(),
        .my_car_on(),.shift_a(),.mute(),.explo_t(),.skid_on(),.alarm());
endmodule
