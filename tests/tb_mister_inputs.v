// SPDX-License-Identifier: GPL-3.0-or-later
// The MiSTer-devel build's inputs (plan milestone 3): hps_io's joystick,
// analog pedal, trigger, spinner, mouse and DIP file driven into
// mister/rtl/monacogp_top.v as hps_io gives them, and read where the game
// takes them: the cabinet stand-in (monacogp_gtest.v: coin, credit, the
// pedal's two lines, the gear lever, the changeover switch), the handle board
// (monacogp_handle.v: HAN-L-CP and HAN-R-CP) and the board selection.
// No PROMs are loaded: none of this needs them.
//
// Checked:
// - Coin (joystick bit 7) closes the coin switch, Start (bit 6) the credit
//   switch, Gear (bit 5) changes the lever over once per press, Scoreboard
//   (bit 8) reaches the game; DIP bit 0 is the changeover switch.
// - The pedal through the shell, as tests/tb_gtest_trigger.v has it for the
//   stand-in alone: the trigger's four positions (0, 64, 128, 192), the
//   right stick pushed up, the further of the two, stick down is nothing.
// - Issue #180: Accelerate held with the trigger at half or the stick at
//   half leaves the pedal at half; Accelerate alone floors it.
// - The wheel through the handle board: joystick right for two frames gives
//   HAN-R-CP pulses and no HAN-L-CP, one per four sensor steps (24 steps at
//   Normal: 6 pulses, one more or less allowed for where the strobe starts;
//   40 at +3: 10), and left the same the other way. The left stick half
//   way (32) for two frames gives half of that, with right pressed too, and
//   its Y axis does nothing. A spinner count of -2 at
//   Normal (8 steps) gives 2 right pulses. A mouse movement of +8 (32 steps
//   right) gives right pulses only; their number is printed, not checked (the
//   sensors move one step a line then, faster than the handle board's
//   pulse and clear, about 0.44 ms).
// - The DIP file: the Pro MRA's 00 80 selects the Pro board, bit 14 (RAM
//   reset) pulls /RAM RESET low only on it; Monaco GP's 00 00 selects the
//   original board.
// +PART=1 runs the DIP file, the buttons and the pedal only, +PART=2 the
// wheel from the joystick, +PART=3 the wheel from the left stick, the spinner
// and the mouse; without it all of them. scripts/run_tests.py runs the three
// side by side.
`timescale 1ns/1ps
module tb_mister_inputs;
    reg clk = 0;
    always #11.640 clk = ~clk;           // 42.954545 MHz
    reg clk_snd = 0;
    always #10.417 clk_snd = ~clk_snd;   // 48 MHz, the sound board's

    reg         sh_reset = 1, dl = 0, iwr = 0;
    reg  [15:0] idx = 0;
    reg  [26:0] ia = 0;
    reg   [7:0] id = 0;
    reg  [31:0] joy = 0;
    reg  [15:0] lanalog = 0;
    reg  [15:0] ranalog = 0;
    reg   [7:0] rtrig = 0;
    reg   [8:0] spinner = 0;
    reg  [24:0] mouse = 0;
    reg   [2:0] speed = 0;
    wire        lhbl, lvbl;

    monacogp_top sh(
        .clk(clk),.clk_snd(clk_snd),.reset(sh_reset),
        .ioctl_download(dl),.ioctl_upload(1'b0),.ioctl_index(idx),.ioctl_wr(iwr),
        .ioctl_addr(ia),.ioctl_dout(id),.ioctl_din(),.core_mod(),
        .joystick_0(joy),.joystick_l_analog_0(lanalog),.joystick_r_analog_0(ranalog),.joystick_rt_analog_0(rtrig),
        .spinner_0(spinner),.ps2_mouse(mouse),
        .flip(1'b0),.hide_score(1'b0),.hide_gear(1'b0),.back_speaker(1'b0),
        .r109(1'b1),.wheel_speed(speed),
        .pxl_cen(),.red(),.green(),.blue(),
        .LHBL(lhbl),.LVBL(lvbl),.HS(),.VS(),.snd_left(),.snd_right());

    integer errors = 0;
    task fail(input [8*72-1:0] what);
        begin
            $display("FAIL %0s", what);
            errors = errors + 1;
        end
    endtask

    // ------------------------------------------------------------ ioctl
    task dip_file(input [7:0] b0, input [7:0] b1);
        begin
            @(negedge clk); idx = 16'd254; dl = 1;
            @(negedge clk); ia = 0; id = b0; iwr = 1; @(negedge clk); iwr = 0;
            repeat(4) @(negedge clk);
            @(negedge clk); ia = 1; id = b1; iwr = 1; @(negedge clk); iwr = 0;
            repeat(4) @(negedge clk);
            dl = 0;
            repeat(4) @(negedge clk);
        end
    endtask

    // ------------------------------------------------------------ handle pulses
    integer hl = 0, hr = 0;
    reg hl_l = 0, hr_l = 0;
    always @(posedge clk) begin
        hl_l <= sh.u_game.han_l_cp;
        hr_l <= sh.u_game.han_r_cp;
        if (sh.u_game.han_l_cp && !hl_l) hl = hl + 1;
        if (sh.u_game.han_r_cp && !hr_l) hr = hr + 1;
    end
    task frames(input integer n);
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(negedge lvbl); @(posedge lvbl);
            end
        end
    endtask
    // let the sensors catch up and the handle board's last pulse end
    task settle;
        begin repeat(30) @(posedge lhbl); end
    endtask
    task check_pulses(input integer want_l, input integer want_r, input integer tol,
                      input [8*48-1:0] what);
        begin
            if (hl < want_l - tol || hl > want_l + tol || hr < want_r - tol || hr > want_r + tol) begin
                $display("FAIL %0s: %0d left, %0d right pulses, expected %0d, %0d (+-%0d)",
                    what, hl, hr, want_l, want_r, tol);
                errors = errors + 1;
            end else
                $display("  %0s: %0d left, %0d right pulses", what, hl, hr);
            hl = 0; hr = 0;
        end
    endtask

    // ------------------------------------------------------------ pedal
    // the stand-in moves one position every 65536 clocks
    task pedal(input [7:0] t, input [7:0] stick, input acc, input [1:0] want,
               input [8*48-1:0] what);
        begin
            @(negedge clk); rtrig = t; ranalog = {stick, 8'd0}; joy[4] = acc;
            repeat(4*65536+8) @(posedge clk);
            if (sh.u_game.acce_ab !== want) begin
                $display("FAIL %0s: pedal lines %b, expected %b", what, sh.u_game.acce_ab, want);
                errors = errors + 1;
            end
        end
    endtask

    integer part;
    initial begin
        if (!$value$plusargs("PART=%d", part)) part = 0;
        if (part < 0 || part > 3) $fatal(1, "PART must be 1, 2 or 3");
        repeat(20) @(negedge clk);
        sh_reset = 0;
        dip_file(8'h00, 8'h00);
        wait (!sh.game_rst);
        repeat(20) @(negedge clk);

        if (part == 0 || part == 1) begin
        // ---- board selection and DIP switches
        if (sh.u_game.pro !== 1'b0) fail("Monaco GP DIP file 00 00: Pro board selected");
        dip_file(8'h01, 8'h00);
        if (sh.u_game.two_play !== 1'b1) fail("DIP bit 0 does not set the changeover switch");
        dip_file(8'h00, 8'h40);
        if (sh.u_game.ram_reset_n !== 1'b1) fail("RAM reset switch acts on the original board");
        dip_file(8'h00, 8'h80);
        if (sh.u_game.pro !== 1'b1) fail("Pro DIP file 00 80: Pro board not selected");
        if (sh.u_game.ram_reset_n !== 1'b1) fail("Pro board: /RAM RESET low with the switch off");
        dip_file(8'h00, 8'hC0);
        repeat(4) @(negedge clk);
        if (sh.u_game.ram_reset_n !== 1'b0) fail("Pro board: RAM reset switch on, /RAM RESET high");
        dip_file(8'h00, 8'h00);
        if (sh.u_game.pro !== 1'b0 || sh.u_game.two_play !== 1'b0) fail("DIP file 00 00 not restored");

        // ---- buttons
        @(negedge clk); joy[7] = 1; repeat(4) @(negedge clk);
        if (sh.u_game.coin_sw !== 1'b1) fail("Coin does not close the coin switch");
        joy[7] = 0; repeat(4) @(negedge clk);
        if (sh.u_game.coin_sw !== 1'b0) fail("coin switch stays closed");
        joy[6] = 1; repeat(4) @(negedge clk);
        if (sh.u_game.credit_sw !== 1'b1) fail("Start does not close the credit switch");
        joy[6] = 0; repeat(4) @(negedge clk);
        joy[8] = 1; repeat(4) @(negedge clk);
        if (sh.u_game.joy_n[6] !== 1'b0) fail("Scoreboard does not reach the game");
        joy[8] = 0; repeat(4) @(negedge clk);
        if (sh.u_game.high_gear !== 1'b0) fail("gear not low after reset");
        joy[5] = 1; repeat(4) @(negedge clk);
        if (sh.u_game.high_gear !== 1'b1) fail("Gear press: lever not in high");
        repeat(400) @(negedge clk);
        if (sh.u_game.high_gear !== 1'b1) fail("Gear held: lever changed more than once");
        joy[5] = 0; repeat(4) @(negedge clk);
        if (sh.u_game.high_gear !== 1'b1) fail("Gear released: lever changed");
        joy[5] = 1; repeat(4) @(negedge clk); joy[5] = 0; repeat(4) @(negedge clk);
        if (sh.u_game.high_gear !== 1'b0) fail("second Gear press: lever not back in low");

        // ---- pedal (tests/tb_gtest_trigger.v's positions, through the shell)
        pedal(  0, 8'h00, 0, 2'b11, "released");
        pedal( 64, 8'h00, 0, 2'b01, "trigger 64");
        pedal(128, 8'h00, 0, 2'b00, "trigger 128");
        pedal(192, 8'h00, 0, 2'b10, "trigger 192");
        pedal(255, 8'h00, 0, 2'b10, "trigger 255");
        pedal(  0, 8'h00, 0, 2'b11, "released again");
        pedal(  0, 8'hC0, 0, 2'b00, "stick up half");
        pedal( 64, 8'hA0, 0, 2'b10, "the further of trigger and stick");
        pedal(  0, 8'h64, 0, 2'b11, "stick down");
        pedal(  0, 8'h00, 1, 2'b10, "Accelerate alone");
        pedal(128, 8'h00, 1, 2'b00, "#180: trigger half with Accelerate held");
        pedal(  0, 8'hC0, 1, 2'b00, "#180: stick half with Accelerate held");
        pedal(  0, 8'h00, 1, 2'b10, "Accelerate alone again");
        pedal(  0, 8'h00, 0, 2'b11, "released at the end");

        end

        // ---- wheel through the handle board
        settle; hl = 0; hr = 0;
        if (part == 0 || part == 2) begin
        frames(1);
        @(negedge clk); joy[0] = 1; frames(2); @(negedge clk); joy[0] = 0; settle;
        check_pulses(0, 6, 1, "joystick right, 2 frames, Normal");
        frames(1);
        @(negedge clk); joy[1] = 1; frames(2); @(negedge clk); joy[1] = 0; settle;
        check_pulses(6, 0, 1, "joystick left, 2 frames, Normal");
        @(negedge clk); speed = 3; frames(1);
        @(negedge clk); joy[0] = 1; frames(2); @(negedge clk); joy[0] = 0; settle;
        check_pulses(0, 10, 1, "joystick right, 2 frames, +3");
        @(negedge clk); speed = 0;
        end
        if (part == 0 || part == 3) begin
        frames(1);
        @(negedge clk); lanalog = 16'h7F20; joy[0] = 1; frames(2);
        @(negedge clk); lanalog = 0; joy[0] = 0; settle;
        check_pulses(0, 3, 1, "left stick half right, 2 frames, Normal");
        frames(1);
        @(negedge clk); lanalog = 16'h8080; frames(2); @(negedge clk); lanalog = 0; settle;
        check_pulses(6, 0, 1, "left stick full left, 2 frames, Normal");
        @(negedge clk); spinner = {~spinner[8], 8'hFE}; settle;
        check_pulses(0, 2, 0, "spinner -2, Normal");
        @(negedge clk); mouse = {~mouse[24], 8'd0, 8'd8, 3'b000, 1'b0, 4'b1000}; settle; settle;
        if (hr == 0 || hl != 0) begin
            $display("FAIL mouse +8: %0d left, %0d right pulses, expected right only", hl, hr);
            errors = errors + 1;
        end else
            $display("  mouse +8 (32 steps right): %0d right pulses (not checked)", hr);
        hl = 0; hr = 0;
        end

        if (errors) $fatal(1, "%0d input errors", errors);
        $display("PASS inputs, part %0d (0 = all; 1 = to the DIP file, 2 = joystick wheel, 3 = other wheel): coin, start, gear, scoreboard, changeover switch; pedal trigger 0/64/128/192/255, stick up and down, the further wins; #180 Accelerate held keeps the trigger and stick analog, alone floors; wheel through the handle board, joystick both ways at Normal and +3, left stick, spinner, mouse direction; Pro and RAM reset from the DIP file", part);
        $finish;
    end
endmodule
