// SPDX-License-Identifier: GPL-3.0-or-later
// The MiSTer-devel build's steering wheel (mister/rtl/monacogp_wheel.v with
// MiSTer-devel's spinner.sv). Lines come faster than on MiSTer (one every 8
// clocks, 264 a frame) to keep the run short; only their counts matter.
// Checked: the sensor pair only ever moves one Gray step (00, 01, 11, 10 is
// right), never two; over 10 frames the joystick gives each Wheel speed's
// steps (Normal 120 right and left, +1 139, +2 165, +3 203, -4 40, -3 60,
// -2 80, -1 101, one more or less allowed for where the line count starts);
// a spinner count of -1 is 4 steps right and +1 4 left at Normal, 1 step at
// -4, 8 at +3; a mouse movement of +1 is that many steps right and -1 left at
// each Wheel speed (4, 5, 6, 8, 1, 2, 2, 3); a mouse movement of +100 or -100
// is limited to 64 steps; reset puts the pair at 00.
// The left analog stick over 20 frames at Normal (240 steps at full speed):
// nothing below 16, 60 steps from 16, 120 from 32, 180 from 48 and 240 from
// 64 to 127, the same to the left, and the same quarters at +3 and -4; the
// stick wins over left and right pressed with it, and below 16 they turn the
// wheel at full speed.
`timescale 1ns/1ps
module tb_mister_wheel;
    reg clk = 0;
    always #10 clk = ~clk;
    reg reset = 1, left = 0, right = 0;
    reg [2:0] speed = 0;
    reg [7:0] stick = 0;
    reg [8:0] spinner = 0;
    reg [24:0] mouse = 0;
    reg line = 0, frame = 0;   // frame only paces the bench
    wire [1:0] ab;
    monacogp_wheel dut(.clk(clk),.reset(reset),.line(line),.speed(speed),
        .left(left),.right(right),.stick_x(stick),.spinner(spinner),.ps2_mouse(mouse),.ab(ab));

    // lines and frames
    integer lc = 0, cc = 0;
    always @(posedge clk) begin
        line <= 0; frame <= 0;
        cc = cc + 1;
        if (cc == 8) begin
            cc = 0; line <= 1; lc = lc + 1;
            if (lc == 264) begin lc = 0; frame <= 1; end
        end
    end

    // step counter: +1 for a step right, -1 left, error for a double step
    function integer gray(input [1:0] g);
        gray = g == 2'b00 ? 0 : g == 2'b01 ? 1 : g == 2'b11 ? 2 : 3;
    endfunction
    integer steps = 0, errors = 0, d, k, d_m;
    reg [1:0] abl = 2'b00;
    always @(posedge clk) begin
        if (ab !== abl && !reset) begin
            d = (gray(ab) - gray(abl) + 4) % 4;
            if (d == 1) steps = steps + 1;
            else if (d == 3) steps = steps - 1;
            else begin errors = errors + 1; $display("double step %b -> %b", abl, ab); end
        end
        abl <= ab;
    end

    task frames(input integer n);
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) @(posedge frame);
        end
    endtask
    task settle;   // long enough for any pending steps to come out
        begin repeat (264*8*2) @(posedge clk); end
    endtask
    task check_steps(input integer want, input [8*40-1:0] what);
        begin
            if (steps !== want) begin
                $display("FAIL %0s: %0d steps, expected %0d", what, steps, want);
                errors = errors + 1;
            end
            steps = 0;
        end
    endtask
    // the joystick: steps over 10 frames, one more or less allowed
    task check_about(input integer want, input [8*40-1:0] what);
        begin
            if (steps < want - 1 || steps > want + 1) begin
                $display("FAIL %0s: %0d steps, expected %0d", what, steps, want);
                errors = errors + 1;
            end
            steps = 0;
        end
    endtask

    // the left stick (and left, right) held for 20 frames, two more or less
    task stick_run(input [7:0] sx, input l, input r, input integer want, input [8*40-1:0] what);
        begin
            @(negedge clk); stick = sx; left = l; right = r; frames(20);
            @(negedge clk); stick = 0; left = 0; right = 0; settle;
            if (steps < want - 2 || steps > want + 2 || (want == 0 && steps != 0)) begin
                $display("FAIL %0s: %0d steps, expected %0d", what, steps, want);
                errors = errors + 1;
            end
            steps = 0;
        end
    endtask

    initial begin
        repeat (20) @(posedge clk);
        if (ab !== 2'b00) begin $display("FAIL reset: ab=%b", ab); errors = errors + 1; end
        reset = 0;
        @(posedge frame);
        // joystick: hold for 10 frames at each speed
        @(negedge clk); right = 1; frames(10); @(negedge clk); right = 0; settle;
        check_about(120, "joystick right, Normal");
        @(negedge clk); left = 1; frames(10); @(negedge clk); left = 0; settle;
        check_about(-120, "joystick left, Normal");
        for (k = 1; k < 8; k = k + 1) begin
            @(negedge clk); speed = k; right = 1; frames(10); @(negedge clk); right = 0; settle;
            check_about(k == 1 ? 139 : k == 2 ? 165 : k == 3 ? 203 : k == 4 ? 40 :
                        k == 5 ? 60 : k == 6 ? 80 : 101, "joystick right, other speeds");
        end
        @(negedge clk); speed = 0;
        // left stick, alone and with the direction MiSTer may add
        stick_run(8'd15,  0, 0,    0, "stick 15");
        stick_run(8'd16,  0, 0,   60, "stick 16");
        stick_run(8'd31,  0, 0,   60, "stick 31");
        stick_run(8'd32,  0, 0,  120, "stick 32");
        stick_run(8'd48,  0, 0,  180, "stick 48");
        stick_run(8'd63,  0, 0,  180, "stick 63");
        stick_run(8'd64,  0, 0,  240, "stick 64");
        stick_run(8'd127, 0, 0,  240, "stick 127");
        stick_run(8'hF1,  0, 0,    0, "stick -15");
        stick_run(8'hEF,  0, 0,  -60, "stick -17");
        stick_run(8'hDF,  0, 0, -120, "stick -33");
        stick_run(8'hCF,  0, 0, -180, "stick -49");
        stick_run(8'hBF,  0, 0, -240, "stick -65");
        stick_run(8'h80,  0, 0, -240, "stick -128");
        stick_run(8'd20,  0, 1,   60, "stick 20 with right");
        stick_run(8'hDF,  1, 0, -120, "stick -33 with left");
        stick_run(8'hDF,  0, 1, -120, "stick -33 with right");
        stick_run(8'd33,  1, 0,  120, "stick 33 with left");
        stick_run(8'd10,  0, 1,  240, "stick 10 with right");
        stick_run(8'hF6,  1, 0, -240, "stick -10 with left");
        speed = 3;
        stick_run(8'd32,  0, 0,  203, "stick 32 at +3");
        speed = 4;
        stick_run(8'hCF,  0, 0,  -60, "stick -49 at -4");
        speed = 0;
        // spinner: toggle bit 8 with a signed count
        @(negedge clk); spinner = {~spinner[8], 8'hFF}; settle;
        check_steps(4, "spinner -1");
        @(negedge clk); spinner = {~spinner[8], 8'h01}; settle;
        check_steps(-4, "spinner +1");
        @(negedge clk); speed = 4; spinner = {~spinner[8], 8'hFF}; settle;
        check_steps(1, "spinner -1 at -4");
        @(negedge clk); speed = 3; spinner = {~spinner[8], 8'hFF}; settle;
        check_steps(8, "spinner -1 at +3");
        @(negedge clk); speed = 0;
        // mouse: bit 24 toggles with each packet; X in {bit 4, bits 15:8}
        // positive is a movement to the right
        for (k = 0; k < 8; k = k + 1) begin
            d_m = k == 0 ? 4 : k == 1 ? 5 : k == 2 ? 6 : k == 3 ? 8 :
                  k == 4 ? 1 : k == 5 ? 2 : k == 6 ? 2 : 3;
            @(negedge clk); speed = k; mouse = {~mouse[24], 8'd0, 8'h01, 3'd0, 1'b0, 4'd0}; settle;
            check_steps(d_m, "mouse +1, each speed");
            @(negedge clk); mouse = {~mouse[24], 8'd0, 8'hFF, 3'd0, 1'b1, 4'd0}; settle;
            check_steps(-d_m, "mouse -1, each speed");
        end
        @(negedge clk); speed = 0;
        @(negedge clk); mouse = {~mouse[24], 8'd0, 8'h64, 3'd0, 1'b0, 4'd0}; settle;
        check_steps(64, "mouse +100 (limited)");
        @(negedge clk); mouse = {~mouse[24], 8'd0, 8'h9C, 3'd0, 1'b1, 4'd0}; settle;
        check_steps(-64, "mouse -100 (limited)");
        @(negedge clk); reset = 1; repeat (4) @(posedge clk);
        if (ab !== 2'b00) begin $display("FAIL reset: ab=%b", ab); errors = errors + 1; end
        if (errors) $fatal(1, "%0d wheel errors", errors);
        $display("PASS wheel: single Gray steps only; joystick steps over 10 frames at all eight Wheel speeds (Normal 120 both ways); left stick at 0, 25, 50, 75 and 100 %% of them both ways, over left and right; spinner -1/+1 = 4 steps right/left at Normal, 1 at -4, 8 at +3; mouse +1/-1 = right/left at all eight Wheel speeds; mouse +100/-100 limited, 64 steps; reset at 00");
        $finish;
    end
endmodule
