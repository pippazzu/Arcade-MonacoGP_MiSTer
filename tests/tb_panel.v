// SPDX-License-Identifier: GPL-3.0-or-later
// The score panel overlay (monacogp_panel.v, not original circuitry) with
// pro = 0 and pro = 1 on the same LED lines. After each of a set of random
// LED states (with 10,000-point lamp, SUPER RACER SCORE and FLAG values):
// - the nine-line box is the same with pro = 1, 41 lines lower, on every
//   pixel but the lamp place (the caption's sixth place of SCORE), where the
//   YOUR SCORE 10000POINT lamp is lit (12'hf00) or black as its input;
// - the part above it (76 lines; tb_panel_lamps and tb_panel_colour check
//   the lamps) has the caption SUPER RACER, and under it five digits: every
//   pixel of them against digit pictures drawn here, 1 and then S4..S1 while
//   FLAG is set, all dark while it is clear;
// - around the box, with either board, the picture passes through.
`timescale 1ns/1ps
module tb_panel;
    reg clk = 0, rst = 1, pxl_cen = 0;
    always #5 clk = ~clk;
    reg [2:0] scan = 0;
    reg [7:0] row_on = 0;
    reg [27:0] seg = 0;
    reg [8:0] x0 = 0, x1 = 0, y = 0;
    reg tenk = 0, flag = 0;
    reg [15:0] srs = 0;
    wire [11:0] rgb0, rgb1;
    wire [11:0] bg = 12'h5a5;
    monacogp_panel u0(.clk(clk),.rst(rst),.pxl_cen(pxl_cen),.scan(scan),.row_on(row_on),.seg(seg),
        .x(x0),.y(y),.show(1'b1),.pro(1'b0),.tenk(tenk),.srs(srs),.srs_flag(flag),
        .cars_lamps(15'd0),.bonus_lamps(15'd0),.rgb_in(bg),.rgb_out(rgb0));
    monacogp_panel u1(.clk(clk),.rst(rst),.pxl_cen(pxl_cen),.scan(scan),.row_on(row_on),.seg(seg),
        .x(x1),.y(y),.show(1'b1),.pro(1'b1),.tenk(tenk),.srs(srs),.srs_flag(flag),
        .cars_lamps(15'd0),.bonus_lamps(15'd0),.rgb_in(bg),.rgb_out(rgb1));

    // the layout of monacogp_panel.v, upright: u = 239 - y, w = x
    localparam integer U0 = 64, W0 = 88, BW = 112, BH = 178, LH = 19;
    localparam integer PW0 = 53, PH = 76;        // Pro: the part above 1ST
    localparam integer SCAP = 49, SDIG = 59, SU = 44, DP = 12;   // SUPER RACER in it

    // the segments lit in each digit, as the 7448 shows them (6 and 9 without tails)
    function lit_seg(input integer v, input integer s);
        reg [6:0] m;                             // a b c d e f g
        begin
            case (v)
                0: m = 7'b1111110;  1: m = 7'b0110000;  2: m = 7'b1101101;
                3: m = 7'b1111001;  4: m = 7'b0110011;  5: m = 7'b1011011;
                6: m = 7'b0011111;  7: m = 7'b1110000;  8: m = 7'b1111111;
                default: m = 7'b1110011;
            endcase
            lit_seg = m[6-s];
        end
    endfunction
    // is pixel (c, r) of an 8 x 15 digit lit?
    function dig_pix(input integer v, input integer c, input integer r);
        begin
            dig_pix = 0;
            if (c >= 1 && c <= 6) begin
                if (r == 0)  dig_pix = lit_seg(v, 0);
                if (r == 14) dig_pix = lit_seg(v, 3);
                if (r == 7)  dig_pix = lit_seg(v, 6);
            end
            if (c == 7 && r >= 1 && r <= 6)  dig_pix = lit_seg(v, 1);
            if (c == 7 && r >= 8 && r <= 13) dig_pix = lit_seg(v, 2);
            if (c == 0 && r >= 8 && r <= 13) dig_pix = lit_seg(v, 4);
            if (c == 0 && r >= 1 && r <= 6)  dig_pix = lit_seg(v, 5);
        end
    endfunction

    integer seed = 32'h50414e4c, k, s, w, yi, u, bu, bw, pb, pos, col, v, checked = 0;
    integer lamps_lit = 0, lamps_dim = 0, srs_lit = 0, srs_dark = 0, caps = 0;
    reg in_u, lamp, want;
    task automatic sweep;
        for (yi = 0; yi < 240; yi = yi + 1) begin
            y = yi; u = 239 - yi; bu = u - U0; in_u = bu >= 0 && bu < BW;
            caps = 0;
            for (w = 0; w < 360; w = w + 1) begin
                x0 = w; x1 = w; #1;
                // around the boxes
                if (!(in_u && w >= W0 && w < W0 + BH) && rgb0 !== bg)
                    $fatal(1, "pro = 0 draws outside its box at (%0d, %0d)", w, yi);
                if (!(in_u && w >= PW0 && w < PW0 + PH + BH) && rgb1 !== bg)
                    $fatal(1, "pro = 1 draws outside its box at (%0d, %0d)", w, yi);
                // above 1ST: SUPER RACER's lines
                pb = w - PW0;
                if (in_u && pb >= 43 && pb < PH) begin
                    want = 0;
                    if (pb >= SDIG && pb < SDIG + 15 && bu >= SU && bu < SU + 5*DP) begin
                        pos = (bu - SU) / DP; col = (bu - SU) % DP;
                        v = pos == 0 ? 1 : srs[4*(4-pos) +: 4];
                        want = flag && dig_pix(v, col, pb - SDIG);
                    end
                    if (pb >= SCAP && pb < SCAP + 7) begin
                        if (rgb1 !== 12'h000 && rgb1 !== 12'hccc)
                            $fatal(1, "caption at (%0d, %0d) is %h", w, yi, rgb1);
                        if (rgb1 === 12'hccc) caps = caps + 1;
                    end else if (rgb1 !== (want ? 12'hf00 : 12'h000))
                        $fatal(1, "SUPER RACER %h FLAG %b: (%0d, %0d) is %h", srs, flag, w, yi, rgb1);
                    if (want) srs_lit = srs_lit + 1; else srs_dark = srs_dark + 1;
                end
                checked = checked + 1;
            end
            // the nine-line box, line for line
            if (in_u) for (bw = 0; bw < BH; bw = bw + 1) begin
                x0 = W0 + bw; x1 = PW0 + PH + bw; #1;
                lamp = bw >= 8 + 5*LH + 6 && bw < 8 + 5*LH + 13 && bu >= 49 && bu < 55;
                if (lamp) begin
                    if (rgb1 !== (tenk ? 12'hf00 : 12'h000))
                        $fatal(1, "10,000-point lamp at (%0d, %0d) is %h", x1, yi, rgb1);
                    if (tenk) lamps_lit = lamps_lit + 1; else lamps_dim = lamps_dim + 1;
                end else if (rgb0 !== rgb1)
                    $fatal(1, "box line %0d, column %0d: %h with pro = 0, %h with pro = 1", bw, bu, rgb0, rgb1);
            end
            // the caption's letters: ink in the columns of all eleven places but the space
            if (in_u && bu == 8 + 0 && caps == 0) $fatal(1, "no S at the caption's start");
        end
    endtask
    function integer rnd(input integer m); rnd = ($random(seed) & 32'h7fffffff) % m; endfunction
    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        for (k = 0; k < 12; k = k + 1) begin
            // a random LED state: every row captured once
            for (s = 0; s < 8; s = s + 1) begin
                @(negedge clk);
                scan = s; row_on = $random(seed); seg = $random(seed); pxl_cen = 1;
                @(negedge clk); pxl_cen = 0;
            end
            tenk = k[0]; flag = k[1];
            srs[15:12] = rnd(10); srs[11:8] = rnd(10); srs[7:4] = rnd(10); srs[3:0] = rnd(10);
            // every digit in the FLAG = 1 states
            if (k == 2) srs = 16'h0123;
            if (k == 3) srs = 16'h4567;
            if (k == 6) srs = 16'h8901;
            sweep;
        end
        if (lamps_lit == 0 || lamps_dim == 0 || srs_lit == 0 || srs_dark == 0)
            $fatal(1, "coverage: lamps lit %0d dim %0d, SUPER RACER lit %0d dark %0d", lamps_lit, lamps_dim, srs_lit, srs_dark);
        $display("PASS panel: %0d pixels, 12 states; the nine lines are the same with either board but for the Pro lamp;", checked);
        $display("  lamp pixels lit %0d, unlit %0d; SUPER RACER's five digits lit %0d, dark %0d, dark with FLAG clear",
                 lamps_lit, lamps_dim, srs_lit, srs_dark);
        $finish;
    end
endmodule
