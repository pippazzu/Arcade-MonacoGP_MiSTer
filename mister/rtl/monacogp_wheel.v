// SPDX-License-Identifier: GPL-3.0-or-later
// Monaco GP for MiSTer: the steering wheel. Not original circuitry: the
// cabinet's wheel turns a slotted disc between two optical sensors (the
// handle board 96599, monacogp_handle.v, reads them as a quadrature pair).
// Here a spinner, the mouse, the left analog stick or the joystick's left
// and right stand in for it.
//
// MiSTer-devel's spinner module (rtl/mister-devel/spinner.sv, copied
// unchanged from Arcade-MCR3_MiSTer) keeps the count of where the wheel
// should be: one copy for the spinner and the joystick, one for the mouse.
// Each spinner_out step is one sensor step. Below, the sensor pair follows
// that count a step at a time, at most one step per picture line (15.6 kHz),
// as the Gray code 00, 01, 11, 10 (turning right) or back.
//
// Joystick right turns right, and so does a mouse movement to the right (a
// positive value from MiSTer). A spinner movement with a negative value turns
// right. OSD Wheel speed (speed, eight levels) sets both
// how fast the joystick turns the wheel and how many steps each mouse or
// spinner count is:
//
//   speed  OSD     joystick steps/frame  steps per mouse or spinner count
//   0      Normal  12                    4
//   1      +1      14 (13.9)             5
//   2      +2      16 (16.5)             6
//   3      +3      20 (20.3)             8
//   4      -4       4                    1
//   5      -3       6                    2
//   6      -2       8                    2
//   7      -1      10 (10.2)             3
//
// The joystick moves the count one step every P lines (264 lines a frame).
// The left analog stick turns the wheel the same way at 25, 50, 75 or 100 %
// of that speed: from 16, 32, 48 and 64 of its 127. While it is that far to a
// side it decides alone: MiSTer can give the same stick as left and right
// too, which would turn the wheel at full speed.
// A mouse or spinner movement is limited to 64 steps, and the sensors never
// fall more than 64 steps behind the count (the rest is dropped).
module monacogp_wheel(
    input            clk,
    input            reset,
    input            line,        // one clock per picture line
    input      [2:0] speed,       // OSD Wheel speed, see above
    input            left,        // joystick, active high
    input            right,
    input      [7:0] stick_x,     // left analog stick, X: signed, right positive
    input      [8:0] spinner,     // hps_io spinner_0: toggle, signed count
    input     [24:0] ps2_mouse,   // hps_io ps2_mouse
    output     [1:0] ab           // {A, B}: the two sensors
);
    // P, lines per joystick step, and steps per mouse or spinner count
    function [10:0] speed_table(input [2:0] sp);
        case (sp)
            3'd0: speed_table = {7'd22, 4'd4};
            3'd1: speed_table = {7'd19, 4'd5};
            3'd2: speed_table = {7'd16, 4'd6};
            3'd3: speed_table = {7'd13, 4'd8};
            3'd4: speed_table = {7'd66, 4'd1};
            3'd5: speed_table = {7'd44, 4'd2};
            3'd6: speed_table = {7'd33, 4'd2};
            default: speed_table = {7'd26, 4'd3};
        endcase
    endfunction
    wire [6:0] period;
    wire [3:0] scale;
    assign {period, scale} = speed_table(speed);

    // The joystick's strobe: one pulse every P lines
    reg [6:0] lcnt = 7'd0;
    reg       strobe = 1'b0;
    always @(posedge clk) begin
        strobe <= 1'b0;
        if (line) begin
            if (lcnt >= period - 7'd1) begin
                lcnt   <= 7'd0;
                strobe <= 1'b1;
            end else begin
                lcnt <= lcnt + 7'd1;
            end
        end
    end

    // The left stick: quarters of the joystick's speed, 0 (not in use) to 4
    wire [7:0] tilt     = stick_x[7] ? ~stick_x : stick_x;   // 0..127
    wire [2:0] quarters = tilt[6] ? 3'd4 : {1'b0, tilt[5:4]};
    wire       stick_on = quarters != 3'd0;
    wire       go_left  = stick_on ?  stick_x[7] : left;
    wire       go_right = stick_on ? ~stick_x[7] : right;

    // Of every four strobes, the ones that turn the wheel
    reg  [1:0] turn = 2'd0;
    always @(posedge clk) if (strobe) turn <= turn + 2'd1;
    reg pass;
    always @* case (quarters)
        3'd1:    pass = turn == 2'd0;
        3'd2:    pass = !turn[0];
        3'd3:    pass = turn != 2'd3;
        default: pass = 1'b1;             // full speed, or left and right
    endcase

    // A signed count times scale, limited to -64..64
    function [7:0] scaled(input [7:0] c, input [3:0] s);
        reg signed [12:0] p;
        begin
            p = $signed(c) * $signed({1'b0, s});
            scaled = p > 13'sd64 ? 8'd64 : p < -13'sd64 ? 8'hC0 : p[7:0];
        end
    endfunction

    // spinner.sv steps its count by INC on the strobe's rising edge while
    // minus or plus is held, and by spin_in * INC_SPINNER on each toggle of
    // spin_in[8]; spin_out is the count divided by 4, so INC = 4 is one step.
    wire [7:0] pos_sj, pos_m;
    spinner #(.INC_NORMAL(4), .INC_FAST(4), .INC_SPINNER(-4)) u_spin_joy(
        .clk      ( clk       ),
        .reset    ( reset     ),
        .minus    ( go_left   ),
        .plus     ( go_right  ),
        .fast     ( 1'b0      ),
        .strobe   ( strobe & pass ),
        .spin_in  ( {spinner[8], scaled(spinner[7:0], scale)} ),
        .spin_out ( pos_sj    )
    );

    // The mouse's X movement as a spinner input: the packet toggle and the
    // movement, first limited to -64..64 counts
    wire [8:0] mdx = {ps2_mouse[4], ps2_mouse[15:8]};
    wire [7:0] mdx_lim = (mdx[8] && mdx < 9'h1C0) ? 8'hC0 :
                         (!mdx[8] && mdx > 9'd64) ? 8'd64 : mdx[7:0];
    spinner #(.INC_NORMAL(0), .INC_FAST(0), .INC_SPINNER(4)) u_spin_mouse(
        .clk      ( clk       ),
        .reset    ( reset     ),
        .minus    ( 1'b0      ),
        .plus     ( 1'b0      ),
        .fast     ( 1'b0      ),
        .strobe   ( 1'b0      ),
        .spin_in  ( {ps2_mouse[24], scaled(mdx_lim, scale)} ),
        .spin_out ( pos_m     )
    );

    // The sensors follow target = pos_sj + pos_m. pos is the count they show;
    // both wrap at 256, so the signed difference tells the way.
    wire [7:0] target = pos_sj + pos_m;
    reg  [7:0] pos   = 8'd0;
    reg  [1:0] phase = 2'd0;
    wire [7:0] diff  = target - pos;
    always @(posedge clk) begin
        if (reset) begin
            pos   <= 8'd0;
            phase <= 2'd0;
        end else if (!diff[7] && diff > 8'd64) begin
            pos   <= target - 8'd64;          // too far behind: drop the rest
        end else if (diff[7] && diff < 8'hC0) begin
            pos   <= target + 8'd64;
        end else if (line && diff != 8'd0) begin
            pos   <= diff[7] ? pos - 8'd1 : pos + 8'd1;
            phase <= diff[7] ? phase - 2'd1 : phase + 2'd1;
        end
    end
    assign ab = {phase[1], phase[1] ^ phase[0]};
endmodule
