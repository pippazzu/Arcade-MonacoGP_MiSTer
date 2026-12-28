// SPDX-License-Identifier: GPL-3.0-or-later
// Monaco GP for MiSTer: the game's memories. Every read port is registered
// once (one clock of latency), with read-before-write on a shared port.
//
// - rom00..rom19: the 20 PROMs, 8800 bytes downloaded through the MRA's
//   index 0, in the MRA's part order: 512 bytes each except rom08, rom09 and
//   rom19 (32 bytes), at the offsets below. That is not rom_manifest.json's
//   order (build/roms/proms.hex is in that order, and the benches reorder
//   it). The download address and data are registered once before the write.
// - flipbuf0..2: monacogp_flip.v's three 64 KB frame buffers, 16 bits wide
//   with byte writes, written on port 0 and read on port 1.
// - score (512 bytes, 16 bits wide) and scoreptr (2 bytes): sheet I's 2111s
//   and 9F's value. They are the NVRAM file (MRA <nvram index="2"
//   size="514"/>), 514 bytes: score first (byte 2n = low byte of word n, 2n+1
//   the high byte), then scoreptr. While nv_active is high (an NVRAM download or
//   upload) the NVRAM address follows the ioctl address and the game's writes
//   are ignored. Not original circuitry: the board's 2111s forget the scores
//   at power-off.
module monacogp_mem(
    input             clk,
    input             clk_snd,      // the sound board's clock: rom19's read port

    // PROM download, already decoded to the game's prog_addr/prom_we
    input      [13:0] prog_addr,
    input      [ 7:0] prog_data,
    input             prom_we,

    // NVRAM file through hps_io (index 2 download, upload)
    input             nv_active,
    input      [ 9:0] nv_addr,
    input      [ 7:0] nv_dout,
    input             nv_wr,
    output reg [ 7:0] nv_din,

    // game side
    input      [ 8:0] rom00_addr, rom01_addr, rom02_addr, rom03_addr, rom04_addr,
                      rom05_addr, rom06_addr, rom07_addr,
    input      [ 4:0] rom08_addr, rom09_addr,
    input      [ 8:0] rom10_addr, rom11_addr, rom12_addr, rom13_addr, rom14_addr,
                      rom15_addr, rom16_addr, rom17_addr, rom18_addr,
    input      [ 4:0] rom19_addr,
    output     [ 7:0] rom00_data, rom01_data, rom02_data, rom03_data, rom04_data,
                      rom05_data, rom06_data, rom07_data, rom08_data, rom09_data,
                      rom10_data, rom11_data, rom12_data, rom13_data, rom14_data,
                      rom15_data, rom16_data, rom17_data, rom18_data, rom19_data,

    input      [15:1] flip_wr_addr, flip_rd_addr,
    input      [ 1:0] flip_wr_we,
    input      [15:0] flipbuf0_din, flipbuf1_din, flipbuf2_din,
    output     [15:0] flipbuf0_dout, flipbuf1_dout, flipbuf2_dout,
    output     [15:0] flipread0_data, flipread1_data, flipread2_data,

    input      [ 8:1] score_addr,
    input      [15:0] score_din,
    input      [ 1:0] score_we,
    output     [15:0] score_dout,
    input             scoreptr_addr,
    input      [ 7:0] scoreptr_din,
    input             scoreptr_we,
    output     [ 7:0] scoreptr_dout
);

    // ------------------------------------------------------------ PROMs
    // Registered download address and data
    reg [13:0] pa;
    reg [ 7:0] pd;
    reg        pw;
    always @(posedge clk) begin
        pa <= prog_addr;
        pd <= prog_data;
        pw <= prom_we && prog_addr < 14'd8800;
    end

    wire [7:0] rq [0:19];
    assign rom00_data = rq[ 0]; assign rom01_data = rq[ 1];
    assign rom02_data = rq[ 2]; assign rom03_data = rq[ 3];
    assign rom04_data = rq[ 4]; assign rom05_data = rq[ 5];
    assign rom06_data = rq[ 6]; assign rom07_data = rq[ 7];
    assign rom08_data = rq[ 8]; assign rom09_data = rq[ 9];
    assign rom10_data = rq[10]; assign rom11_data = rq[11];
    assign rom12_data = rq[12]; assign rom13_data = rq[13];
    assign rom14_data = rq[14]; assign rom15_data = rq[15];
    assign rom16_data = rq[16]; assign rom17_data = rq[17];
    assign rom18_data = rq[18]; assign rom19_data = rq[19];

    // Offsets in the download (the MRA's part order)
    monacogp_prom #(.AW(9),.OFFSET(14'h0000)) u_rom00(clk,pa,pd,pw,rom00_addr,rq[ 0]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0200)) u_rom01(clk,pa,pd,pw,rom01_addr,rq[ 1]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0400)) u_rom02(clk,pa,pd,pw,rom02_addr,rq[ 2]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0600)) u_rom03(clk,pa,pd,pw,rom03_addr,rq[ 3]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0800)) u_rom04(clk,pa,pd,pw,rom04_addr,rq[ 4]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0A00)) u_rom05(clk,pa,pd,pw,rom05_addr,rq[ 5]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0C00)) u_rom06(clk,pa,pd,pw,rom06_addr,rq[ 6]);
    monacogp_prom #(.AW(9),.OFFSET(14'h0E00)) u_rom07(clk,pa,pd,pw,rom07_addr,rq[ 7]);
    monacogp_prom #(.AW(5),.OFFSET(14'h1000)) u_rom08(clk,pa,pd,pw,rom08_addr,rq[ 8]);
    monacogp_prom #(.AW(5),.OFFSET(14'h1020)) u_rom09(clk,pa,pd,pw,rom09_addr,rq[ 9]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1040)) u_rom10(clk,pa,pd,pw,rom10_addr,rq[10]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1240)) u_rom11(clk,pa,pd,pw,rom11_addr,rq[11]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1440)) u_rom12(clk,pa,pd,pw,rom12_addr,rq[12]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1640)) u_rom13(clk,pa,pd,pw,rom13_addr,rq[13]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1840)) u_rom14(clk,pa,pd,pw,rom14_addr,rq[14]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1A40)) u_rom15(clk,pa,pd,pw,rom15_addr,rq[15]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1C40)) u_rom16(clk,pa,pd,pw,rom16_addr,rq[16]);
    monacogp_prom #(.AW(9),.OFFSET(14'h1E40)) u_rom17(clk,pa,pd,pw,rom17_addr,rq[17]);
    monacogp_prom #(.AW(9),.OFFSET(14'h2040)) u_rom18(clk,pa,pd,pw,rom18_addr,rq[18]);
    // rom19 (D-5's prm40.ic21) is read by the sound board, on its own clock
    monacogp_prom_2clk #(.AW(5),.OFFSET(14'h2240)) u_rom19(clk,pa,pd,pw,clk_snd,rom19_addr,rq[19]);

    // ------------------------------------------------------------ frame buffers
    monacogp_dpram16 #(.AW(15)) u_flip0(clk, flip_wr_addr, flipbuf0_din, flip_wr_we,
                                        flipbuf0_dout, flip_rd_addr, flipread0_data);
    monacogp_dpram16 #(.AW(15)) u_flip1(clk, flip_wr_addr, flipbuf1_din, flip_wr_we,
                                        flipbuf1_dout, flip_rd_addr, flipread1_data);
    monacogp_dpram16 #(.AW(15)) u_flip2(clk, flip_wr_addr, flipbuf2_din, flip_wr_we,
                                        flipbuf2_dout, flip_rd_addr, flipread2_data);

    // ------------------------------------------------------------ NVRAM
    // ioctl address 0-511: score, 512-513: scoreptr. The address is registered
    // once, so a write lands one clock after nv_wr.
    reg  [9:0] nv_al;
    reg        nv_wl;
    reg  [7:0] nv_dl;
    always @(posedge clk) begin
        nv_al <= nv_addr;
        nv_wl <= nv_active & nv_wr;
        nv_dl <= nv_dout;
    end
    wire       nv_score = nv_al < 10'd512;
    wire [8:1] s_addr = nv_active ? nv_al[8:1] : score_addr;
    wire [15:0] s_din = nv_active ? {nv_dl, nv_dl} : score_din;
    wire [1:0] s_we   = nv_active ? {2{nv_wl & nv_score}} & (nv_al[0] ? 2'b10 : 2'b01)
                                  : score_we;
    wire       p_addr = nv_active ? nv_al[0] : scoreptr_addr;
    wire [7:0] p_din  = nv_active ? nv_dl : scoreptr_din;
    wire       p_we   = nv_active ? nv_wl & ~nv_score & (nv_al[9:1] == 9'd256) : scoreptr_we;

    monacogp_ram16 #(.AW(8)) u_score(clk, s_addr, s_din, s_we, score_dout);
    monacogp_ram8  #(.AW(1)) u_scoreptr(clk, p_addr, p_din, p_we, scoreptr_dout);

    // Upload data, two clocks after the address (address register, RAM)
    reg nv_hi, nv_sc;
    always @(posedge clk) begin
        nv_hi  <= nv_al[0];
        nv_sc  <= nv_score;
        nv_din <= nv_sc ? (nv_hi ? score_dout[15:8] : score_dout[7:0]) : scoreptr_dout;
    end
endmodule

// A PROM: written during the download, read with one clock of latency
module monacogp_prom #(parameter AW=9, OFFSET=0)(
    input              clk,
    input      [13:0]  wa,
    input      [ 7:0]  wd,
    input              we,
    input      [AW-1:0] ra,
    output reg [ 7:0]  q
);
    (* ramstyle = "no_rw_check" *) reg [7:0] mem[0:(1<<AW)-1];
    wire in_range = wa >= OFFSET && wa < OFFSET + (1<<AW);
    wire [13:0] rel = wa - OFFSET[13:0];
`ifdef SIMULATION
    integer i;
    initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = 8'd0;
`endif
    always @(posedge clk) begin
        if (we && in_range) mem[rel[AW-1:0]] <= wd;
        q <= mem[ra];
    end
endmodule

// A PROM written on wclk (the download) and read on rclk, one clock of
// latency. Only rom19 uses it: the sound board reads it on clk_snd, and the
// download writes it while the game, and so the sound board, is held in reset.
module monacogp_prom_2clk #(parameter AW=5, OFFSET=0)(
    input              wclk,
    input      [13:0]  wa,
    input      [ 7:0]  wd,
    input              we,
    input              rclk,
    input      [AW-1:0] ra,
    output reg [ 7:0]  q
);
    (* ramstyle = "no_rw_check" *) reg [7:0] mem[0:(1<<AW)-1];
    wire in_range = wa >= OFFSET && wa < OFFSET + (1<<AW);
    wire [13:0] rel = wa - OFFSET[13:0];
`ifdef SIMULATION
    integer i;
    initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = 8'd0;
`endif
    always @(posedge wclk) if (we && in_range) mem[rel[AW-1:0]] <= wd;
    always @(posedge rclk) q <= mem[ra];
endmodule

// 16-bit dual-port RAM with byte writes: port 0 read/write, port 1 read
module monacogp_dpram16 #(parameter AW=15)(
    input              clk,
    input      [AW:1]  a0,
    input      [15:0]  d0,
    input      [ 1:0]  we0,
    output     [15:0]  q0,
    input      [AW:1]  a1,
    output     [15:0]  q1
);
    monacogp_dpram8 #(.AW(AW)) u_lo(clk, a0, d0[ 7:0], we0[0], q0[ 7:0], a1, q1[ 7:0]);
    monacogp_dpram8 #(.AW(AW)) u_hi(clk, a0, d0[15:8], we0[1], q0[15:8], a1, q1[15:8]);
endmodule

module monacogp_dpram8 #(parameter AW=15)(
    input              clk,
    input      [AW-1:0] a0,
    input      [ 7:0]  d0,
    input              we0,
    output reg [ 7:0]  q0,
    input      [AW-1:0] a1,
    output reg [ 7:0]  q1
);
    (* ramstyle = "no_rw_check" *) reg [7:0] mem[0:(1<<AW)-1];
`ifdef SIMULATION
    integer i;
    initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = 8'd0;
`endif
    always @(posedge clk) begin
        q0 <= mem[a0];
        if (we0) mem[a0] <= d0;
    end
    always @(posedge clk) q1 <= mem[a1];
endmodule

module monacogp_ram16 #(parameter AW=8)(
    input              clk,
    input      [AW:1]  a,
    input      [15:0]  d,
    input      [ 1:0]  we,
    output     [15:0]  q
);
    monacogp_ram8 #(.AW(AW)) u_lo(clk, a, d[ 7:0], we[0], q[ 7:0]);
    monacogp_ram8 #(.AW(AW)) u_hi(clk, a, d[15:8], we[1], q[15:8]);
endmodule

module monacogp_ram8 #(parameter AW=8)(
    input              clk,
    input      [AW-1:0] a,
    input      [ 7:0]  d,
    input              we,
    output reg [ 7:0]  q
);
    (* ramstyle = "no_rw_check" *) reg [7:0] mem[0:(1<<AW)-1];
`ifdef SIMULATION
    integer i;
    initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = 8'd0;
`endif
    always @(posedge clk) begin
        q <= mem[a];
        if (we) mem[a] <= d;
    end
endmodule
