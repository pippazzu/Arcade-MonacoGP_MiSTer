// SPDX-License-Identifier: GPL-3.0-or-later
// Monaco GP for MiSTer: the game's clock enables from clk (42.954545 MHz).
// - pxl2_cen = clk/3 (14.318 MHz), every third clock from the third.
// - pxl_cen  = clk/6 (7.159 MHz), the first of each pair of pxl2_cen pulses.
// - board_cen = clk/3, two clocks after each pxl2_cen. Only sheet I's rank
//   scan uses it.
module monacogp_cen(
    input      clk,
    output reg pxl_cen   = 1'b0,
    output reg pxl2_cen  = 1'b0,
    output     board_cen
);
    reg [1:0] cnt   = 2'd0;
    reg       phase = 1'b0;
    reg [1:0] dly   = 2'd0;
    always @(posedge clk) begin
        cnt      <= cnt == 2'd2 ? 2'd0 : cnt + 2'd1;
        pxl2_cen <= cnt == 2'd2;
        pxl_cen  <= cnt == 2'd2 && !phase;
        if (cnt == 2'd2) phase <= ~phase;
        dly      <= {dly[0], pxl2_cen};
    end
    assign board_cen = dly[1];
endmodule
