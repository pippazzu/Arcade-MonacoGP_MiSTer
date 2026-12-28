// SPDX-License-Identifier: GPL-3.0-or-later
// The MiSTer-devel build's sound (mister/rtl/monacogp_sound.v): the sound
// board on its own 48 MHz clock beside the game's 42.954545 MHz, and the
// crossings into it. Verilator (--timing); the clocks are exact to 1 fs.
//
// Part 1, 1.4 s with every pad held (the rescue car's siren on, SOUND OUT
// muted as with no coin), against a reference: monacogp_snd_board alone on
// the 48 MHz clock with the same pads, leaving reset on the same clock.
// - SOUND OUT, BACK SOUND OUT and the sample pulse equal on every 48 MHz
//   clock.
// - Model steps: 480,000 a second of simulated time, within 0.01 %.
// - The siren (D-2): its 555 high 0.325 s and low 0.321 s, the sawtooth
//   700 Hz while the 555 is high and 650 Hz while it is low, as
//   docs/SOUND_LOGIC.md gives them for the design; each within 0.5 %.
// - D-5's PROM, read on the sound clock, gives the byte written on the game
//   clock (checked on every 48 MHz clock, throughout).
// Part 2, the crossings, with the pads changed on the game clock:
// - each single pad reaches the board within 100 ns;
// - a one-pixel (six game clocks) low pulse on /F-SOUND reaches it as six or
//   seven sound clocks, and the other cars' block sees it;
// - S-ACCE (all four bits changing at once) and R109 (both bits), 300 changes
//   each at varying phases: the board sees only the old or the new value;
// - the reset reaches the board at once and is released on the sound clock.
`timescale 1ns/1fs
module tb_mister_sound;
    reg clk = 0, clk_snd = 0;
    always #11.640211640 clk = ~clk;         // 42.954545 MHz (23.280423 ns)
    always #10.416666667 clk_snd = ~clk_snd; // 48 MHz

    // pads, on the game clock
    reg        rst = 1;
    reg  [3:0] acce = 0;
    reg        s_acc1_n = 1, coin_in_n = 1, game_n = 1, shift = 0, nonroad_slip_n = 1;
    reg        slip_n = 1, excp = 0, f_sound_n = 1, rescue_cp_n = 0, hiscore_n = 1;
    reg        mute_in = 0, explo_loud = 0, back_mix = 1;
    reg  [1:0] r109 = 0;

    // D-5's PROM: a pattern, written on the game clock
    reg  [7:0] pat [0:31];
    reg [13:0] pa = 0;
    reg  [7:0] pd = 0;
    reg        pw = 0;
    wire [4:0] d5a, r_d5a;
    wire [7:0] d5q;
    monacogp_prom_2clk #(.AW(5),.OFFSET(14'h2240)) u_prom(clk,pa,pd,pw,clk_snd,d5a,d5q);

    wire signed [15:0] snd, snd_b;
    monacogp_sound dut(
        .clk(clk),.rst(rst),.clk_snd(clk_snd),
        .acce(acce),.s_acc1_n(s_acc1_n),.coin_in_n(coin_in_n),.game_n(game_n),.shift(shift),
        .nonroad_slip_n(nonroad_slip_n),.slip_n(slip_n),.excp(excp),.f_sound_n(f_sound_n),
        .rescue_cp_n(rescue_cp_n),.hiscore_n(hiscore_n),.mute_in(mute_in),
        .explo_loud(explo_loud),.back_mix(back_mix),.r109(r109),
        .prom_addr_d5(d5a),.prom_data_d5(d5q),.snd(snd),.snd_b(snd_b));

    // the reference: the board alone on 48 MHz, the pads of part 1
    reg  [7:0] r_q;
    always @(posedge clk_snd) r_q <= pat[r_d5a];
    wire signed [15:0] r_snd, r_snd_b;
    wire r_sample;
    monacogp_snd_board ref_board(
        .clk(clk_snd),.rst(dut.rs[1]),.acce(4'd0),.s_acc1_n(1'b1),.coin_in_n(1'b1),.game_n(1'b1),
        .shift(1'b0),.nonroad_slip_n(1'b1),.slip_n(1'b1),.excp(1'b0),.f_sound_n(1'b1),
        .rescue_cp_n(1'b0),.explo_loud(1'b0),.back_mix(1'b1),.r109(2'd0),.hiscore_n(1'b1),
        .mute_in(1'b0),.prom_addr_d5(r_d5a),.prom_data_d5(r_q),
        .snd(r_snd),.snd_b(r_snd_b),.sample(r_sample),
        .my_car_on(),.shift_a(),.mute(),.explo_t(),.skid_on(),.alarm());

    integer errors = 0, diffs = 0, k;
    reg     part1 = 0;

    // ---- part 1: equality with the reference, D-5's PROM
    reg [4:0] d5a_l = 0;
    always @(posedge clk_snd) begin
        d5a_l <= d5a;
        if (!rst && d5q !== pat[d5a_l]) begin
            if (errors < 8) $display("D-5 PROM: address %0d reads %h, written %h", d5a_l, d5q, pat[d5a_l]);
            errors = errors + 1;
        end
        if (part1 && {snd, snd_b, dut.u_board.sample} !== {r_snd, r_snd_b, r_sample}) begin
            if (diffs < 8) $display("DIFF at %0t: shell %h %h %b, reference %h %h %b",
                                    $realtime, snd, snd_b, dut.u_board.sample, r_snd, r_snd_b, r_sample);
            diffs = diffs + 1;
        end
    end

    // ---- part 1: steps, the 555 and the sawtooth, in simulated time
    localparam signed [35:0] TH = 36'sd7 <<< 28;   // the sawtooth's falls through 7 V
    integer steps = 0, ne = 0, nf, i;
    real    t0 = 0, t1 = 0, te[0:15], tf0, tf1;
    reg     ve[0:15];
    real    hi_s, lo_s, f_hi, f_lo, w;
    integer n_hi, n_lo, nfh, nfl;
    reg signed [35:0] saw_p = 0;
    reg     o555_p = 1;
    real    sf[0:4095];
    integer ns = 0;
    always @(posedge clk_snd) if (part1) begin
        if (dut.u_board.tick) steps = steps + 1;
        if (dut.u_board.u_d2.v_o555 !== o555_p && ne < 16) begin
            te[ne] = $realtime; ve[ne] = dut.u_board.u_d2.v_o555; ne = ne + 1;
        end
        o555_p <= dut.u_board.u_d2.v_o555;
        if (dut.u_board.u_d2.v_saw < TH && saw_p >= TH && ns < 4096) begin
            sf[ns] = $realtime; ns = ns + 1;
        end
        saw_p <= dut.u_board.u_d2.v_saw;
    end

    function real pct(input real a, input real b);
        pct = (a - b) / b * 100.0;
    endfunction
    task near(input [8*24-1:0] what, input real got, input real want, input real tol);
        begin
            $display("%0s: %f, design %f (%0.3f %%)", what, got, want, pct(got, want));
            if (pct(got, want) > tol || pct(got, want) < -tol) begin
                $display("  outside %0.2f %%", tol);
                errors = errors + 1;
            end
        end
    endtask

    // ---- part 2 helpers
    real tc;
    integer m, ticks;
    task wait_clk(input integer n); repeat (n) @(posedge clk); endtask
    // a single pad: change it on the game clock, then time its arrival
    task pad_arrives(input integer which);
        reg want;
        begin
            @(posedge clk); #1;
            case (which)
                0: begin s_acc1_n = ~s_acc1_n; want = s_acc1_n; end
                1: begin coin_in_n = ~coin_in_n; want = coin_in_n; end
                2: begin game_n = ~game_n; want = game_n; end
                3: begin shift = ~shift; want = shift; end
                4: begin nonroad_slip_n = ~nonroad_slip_n; want = nonroad_slip_n; end
                5: begin slip_n = ~slip_n; want = slip_n; end
                6: begin excp = ~excp; want = excp; end
                7: begin f_sound_n = ~f_sound_n; want = f_sound_n; end
                8: begin rescue_cp_n = ~rescue_cp_n; want = rescue_cp_n; end
                9: begin hiscore_n = ~hiscore_n; want = hiscore_n; end
                10: begin mute_in = ~mute_in; want = mute_in; end
                11: begin explo_loud = ~explo_loud; want = explo_loud; end
                default: begin back_mix = ~back_mix; want = back_mix; end
            endcase
            tc = $realtime;
            while (pad_now(which) !== want && $realtime - tc < 1000.0) @(posedge clk_snd);
            if ($realtime - tc > 100.0) begin
                $display("pad %0d reached the board after %0.1f ns", which, $realtime - tc);
                errors = errors + 1;
            end
        end
    endtask
    function pad_now(input integer which);
        case (which)
            0: pad_now = dut.u_board.s_acc1_n;   1: pad_now = dut.u_board.coin_in_n;
            2: pad_now = dut.u_board.game_n;     3: pad_now = dut.u_board.shift;
            4: pad_now = dut.u_board.nonroad_slip_n; 5: pad_now = dut.u_board.slip_n;
            6: pad_now = dut.u_board.excp;       7: pad_now = dut.u_board.f_sound_n;
            8: pad_now = dut.u_board.rescue_cp_n; 9: pad_now = dut.u_board.hiscore_n;
            10: pad_now = dut.u_board.mute_in;   11: pad_now = dut.u_board.explo_loud;
            default: pad_now = dut.u_board.back_mix;
        endcase
    endfunction

    // the board's S-ACCE and R109 may only be the value before a change or
    // after it
    reg [3:0] a_old = 0, a_new = 0;
    reg [1:0] r_old = 0, r_new = 0;
    reg       bus_chk = 0;
    integer   fs_low = 0;
    reg       fs_seen = 0;
    always @(posedge clk_snd) begin
        if (bus_chk && dut.u_board.acce !== a_old && dut.u_board.acce !== a_new) begin
            $display("S-ACCE at the board %b, neither %b nor %b", dut.u_board.acce, a_old, a_new);
            errors = errors + 1;
        end
        if (bus_chk && dut.u_board.r109 !== r_old && dut.u_board.r109 !== r_new) begin
            $display("R109 at the board %b, neither %b nor %b", dut.u_board.r109, r_old, r_new);
            errors = errors + 1;
        end
        if (!dut.u_board.f_sound_n) fs_low = fs_low + 1;
        if (dut.u_board.u_d67.fs_acc) fs_seen = 1;
    end

    initial begin
        for (k = 0; k < 32; k = k + 1) pat[k] = (k * 73 + 41) & 255;
        // D-5's PROM, written on the game clock while in reset
        wait_clk(4);
        for (k = 0; k < 32; k = k + 1) begin
            @(posedge clk); #1; pa = 14'h2240 + k; pd = pat[k]; pw = 1;
        end
        @(posedge clk); #1; pw = 0;
        wait_clk(8);
        @(posedge clk); #1; rst = 0;
        // part 1: the boards leave reset together
        @(negedge dut.rs[1]);
        part1 = 1; t0 = $realtime;
        #1400000000.0;
        part1 = 0; t1 = $realtime;

        $display("part 1: %0.3f s, %0d steps, %0d clocks differ from the reference", (t1 - t0) * 1e-9, steps, diffs);
        if (diffs) errors = errors + 1;
        near("model steps a second", steps / ((t1 - t0) * 1e-9), 480000.0, 0.01);
        // the 555's halves and the tone in each (10 ms after each edge skipped)
        hi_s = 0; lo_s = 0; n_hi = 0; n_lo = 0; f_hi = 0; f_lo = 0; nfh = 0; nfl = 0;
        for (i = 0; i + 1 < ne; i = i + 1) begin
            w = (te[i+1] - te[i]) * 1e-9;
            if (ve[i]) begin hi_s = hi_s + w; n_hi = n_hi + 1; end
            else       begin lo_s = lo_s + w; n_lo = n_lo + 1; end
            nf = 0; tf0 = 0; tf1 = 0;
            for (k = 0; k < ns; k = k + 1)
                if (sf[k] > te[i] + 1.0e7 && sf[k] < te[i+1] - 1.0e7) begin
                    if (nf == 0) tf0 = sf[k];
                    tf1 = sf[k]; nf = nf + 1;
                end
            if (nf > 2) begin
                if (ve[i]) begin f_hi = f_hi + (nf - 1) / ((tf1 - tf0) * 1e-9); nfh = nfh + 1; end
                else       begin f_lo = f_lo + (nf - 1) / ((tf1 - tf0) * 1e-9); nfl = nfl + 1; end
            end
        end
        if (n_hi < 1 || n_lo < 1 || nfh < 1 || nfl < 1) begin
            $display("too few 555 halves: %0d high, %0d low", n_hi, n_lo);
            errors = errors + 1;
        end else begin
            near("555 high (s)", hi_s / n_hi, 0.325, 0.5);
            near("555 low (s)", lo_s / n_lo, 0.321, 0.5);
            near("tone, 555 high (Hz)", f_hi / nfh, 700.0, 0.5);
            near("tone, 555 low (Hz)", f_lo / nfl, 650.0, 0.5);
        end

        // part 2: each single pad
        for (k = 0; k < 13; k = k + 1) begin
            pad_arrives(k);
            wait_clk(5);
            pad_arrives(k);
            wait_clk(5);
        end
        // a one-pixel low pulse on /F-SOUND
        wait_clk(200);
        fs_low = 0; fs_seen = 0;
        @(posedge clk); #1; f_sound_n = 0;          // low for six game clocks
        wait_clk(5);
        @(posedge clk); #1; f_sound_n = 1;
        wait_clk(400);
        $display("one-pixel /F-SOUND pulse: %0d sound clocks low at the board, seen by D-6/D-7: %b", fs_low, fs_seen);
        if (fs_low < 6 || fs_low > 7 || !fs_seen) errors = errors + 1;
        // S-ACCE and R109
        bus_chk = 1;
        for (m = 0; m < 300; m = m + 1) begin
            wait_clk(8 + (m * 7) % 23);
            @(posedge clk); #1;
            a_old = a_new; a_new = (m & 1) ? 4'b1000 : 4'b0111; acce = a_new;
            r_old = r_new; r_new = (m & 1) ? 2'b01 : 2'b10;     r109 = r_new;
        end
        wait_clk(20);
        if (dut.u_board.acce !== a_new || dut.u_board.r109 !== r_new) begin
            $display("S-ACCE / R109 did not arrive: %b %b", dut.u_board.acce, dut.u_board.r109);
            errors = errors + 1;
        end
        bus_chk = 0;
        // the reset
        @(posedge clk); #1; rst = 1;
        @(posedge clk_snd); #1;
        if (dut.u_board.rst !== 1'b1) begin $display("reset not at the board"); errors = errors + 1; end
        wait_clk(10);
        @(posedge clk); #1; rst = 0;
        ticks = 0;
        while (dut.u_board.rst === 1'b1 && ticks < 10) begin @(posedge clk_snd); ticks = ticks + 1; end
        $display("reset released after %0d sound clocks", ticks);
        if (ticks < 2 || ticks > 4) errors = errors + 1;

        if (errors) $fatal(1, "tb_mister_sound: %0d errors", errors);
        $display("PASS tb_mister_sound");
        $finish;
    end
endmodule
