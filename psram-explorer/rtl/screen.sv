// Text screen of the PSRAM explorer: 640x480 at 60 Hz (800 x 525, one pixel per
// clock at 25.2 MHz), 53 x 30 cells of 12x16 pixels, 5x7 font doubled.
// Cell contents come from screen_rom (tools/gen_rom.py): literal characters,
// nibbles from `vals` (blank where `vblk` is set) and dynamic characters.
// Rows 8..10 hold the read capture eye, one pixel per capture point
// (96.45 ps), from the eye RAM. Based on textdisp.sv of PSRAMTest_MiSTer_ch96.

module screen (
    input clk,

    // results (from the PSRAM clock domain: display only)
    input [4:0] k,
    input [1:0] vco,          // 0: 1296, 1: 1200, 2: 1152 MHz
    input [15:0] rq,          // requested clock, BCD tenths of MHz
    input [15:0] mhz_bcd,
    input [5:0] gap,
    input [4:0] bl,
    input pll_err,
    input [2:0] cal_st,
    input [9:0] npts,
    input [9:0] eye_start,
    input [9:0] eye_len,
    input [9:0] cap_pt,
    input signed [7:0] offset,
    input test_rd,
    input [7:0] progress,
    input [31:0] passes,
    input [31:0] errors,
    input [31:0] last_errors,
    input [15:0] badbits,
    input        have_err,
    input [21:0] first_addr,
    input [15:0] first_exp,
    input [15:0] first_got,
    input [31:0] first_pass,

    // eye RAM read port
    output reg [9:0] eye_addr,
    input [1:0] eye_q,

    output reg hs,
    output reg vs,
    output reg hblank,
    output reg vblank,
    output reg [7:0] r,
    output reg [7:0] g,
    output reg [7:0] b
);

    `include "screen_map.vh"

    localparam integer NVAL = 144;
    localparam integer NDCH = 32;

    localparam integer HACT = 640;
    localparam integer HFP = 16;
    localparam integer HSW = 96;
    localparam integer HTOT = 800;
    localparam integer VACT = 480;
    localparam integer VFP = 10;
    localparam integer VSW = 2;
    localparam integer VTOT = 525;
    localparam integer XOFF = 8;
    localparam integer GX0 = 32;    // eye graph: first pixel
    localparam integer GY0 = 132;   // strip
    localparam integer GY1 = 156;
    localparam integer GY2 = 166;   // ticks end

    // ------------------------------------------------ elapsed time (BCD)
    reg [15:0] t_min = 16'h0000;
    reg [7:0] t_sec = 8'h00;
    reg [24:0] div = 25'd0;
    wire running = cal_st == 3'd2;
    always @(posedge clk) begin
        if (!running) begin
            div <= 25'd0;
            t_sec <= 8'h00;
            t_min <= 16'h0000;
        end else if (div == 25'd25199999) begin
            div <= 25'd0;
            if (t_sec[3:0] != 4'd9) begin
                t_sec[3:0] <= t_sec[3:0] + 1'd1;
            end else begin
                t_sec[3:0] <= 4'd0;
                if (t_sec[7:4] != 4'd5) begin
                    t_sec[7:4] <= t_sec[7:4] + 1'd1;
                end else begin
                    t_sec[7:4] <= 4'd0;
                    t_min <= bcd_inc(t_min);
                end
            end
        end else begin
            div <= div + 1'd1;
        end
    end

    function automatic [15:0] bcd_inc(input [15:0] v);
        integer i;
        reg c;
        begin
            c = 1'b1;
            for (i = 0; i < 4; i = i + 1) begin
                if (c) begin
                    if (v[4*i +: 4] == 4'd9) begin
                        v[4*i +: 4] = 4'd0;
                    end else begin
                        v[4*i +: 4] = v[4*i +: 4] + 1'd1;
                        c = 1'b0;
                    end
                end
            end
            bcd_inc = v;
        end
    endfunction

    // ------------------------------------------------ binary to BCD
    // one shared double dabble, round robin over the decimal values
    localparam integer NBIN = 17;
    reg [31:0] bin_in;
    reg [4:0] bsel = 5'd0;
    reg [5:0] bstep = 6'd0;
    reg [31:0] bsh;
    reg [39:0] bacc;
    reg [39:0] bcd [0:NBIN-1];
    wire [9:0] eye_end = eye_start + eye_len - 1'd1;
    wire [7:0] off_abs = offset < 0 ? -offset : offset;

    // ------------------------------------------------ access times
    // CE# low: write 2 + 6 + 4 * bl clocks, read 2 + 6 + 6 + 4 * bl; a
    // cycle adds the CE# high gap. The first read word is captured at the
    // capture point after its last nibble leaves the chip (clock 17).
    // VCO period (ns * 1e4) and phase step (ns * 1e5); the eye graph keeps
    // 96.45 ps per pixel: phase step index = pixel * res / 65536
    wire [13:0] tv_e4 = vco == 2'd1 ? 14'd8333 : vco == 2'd2 ? 14'd8681 : 14'd7716;
    wire [13:0] st_e5 = vco == 2'd1 ? 14'd10417 : vco == 2'd2 ? 14'd10851 : 14'd9645;
    wire [16:0] res = vco == 2'd1 ? 17'd60680 : vco == 2'd2 ? 17'd58252 : 17'd65536;
    wire [11:0] st_bcd = vco == 2'd1 ? 12'h104 : vco == 2'd2 ? 12'h109 : 12'h096;
    wire [31:0] t_e4 = k * tv_e4;                      // clock period, ns * 1e4
    wire [31:0] w_low = (7'd8 + {bl, 2'b00}) * t_e4;
    wire [31:0] w_cyc = (7'd8 + {bl, 2'b00} + gap) * t_e4;
    wire [31:0] r_low = (7'd14 + {bl, 2'b00}) * t_e4;
    wire [31:0] r_cyc = (7'd14 + {bl, 2'b00} + gap) * t_e4;
    wire [31:0] r_first = 5'd17 * t_e4 * 4'd10 + cap_pt * st_e5;

    // MB/s * 10 = 2 * bl bytes / cycle = bl * 2e8 / cycle (ns * 1e4), one
    // division at a time (32 clocks)
    reg [31:0] w_mb;
    reg [31:0] r_mb;
    reg [31:0] dq;
    reg [32:0] dr;
    reg [31:0] dd;
    reg [5:0] dcnt = 6'd0;
    reg dsel = 1'b0;
    always @(posedge clk) begin
        reg [32:0] rn;
        if (dcnt == 6'd0) begin
            dq <= bl * 28'd200000000;
            dr <= 33'd0;
            dd <= dsel ? r_cyc : w_cyc;
            dcnt <= 6'd1;
        end else if (dcnt <= 6'd32) begin
            rn = {dr[31:0], dq[31]};
            if (rn >= {1'b0, dd}) begin
                dr <= rn - {1'b0, dd};
                dq <= {dq[30:0], 1'b1};
            end else begin
                dr <= rn;
                dq <= {dq[30:0], 1'b0};
            end
            dcnt <= dcnt + 1'd1;
        end else begin
            if (dsel) r_mb <= dq; else w_mb <= dq;
            dsel <= ~dsel;
            dcnt <= 6'd0;
        end
    end

    always @(*) begin
        case (bsel)
        4'd0: bin_in = eye_start * st_e5;              // ns * 1e5
        4'd1: bin_in = eye_end * st_e5;
        4'd2: bin_in = eye_len * st_e5;
        4'd3: bin_in = cap_pt * st_e5;
        4'd4: bin_in = gap * t_e4 + 32'd500;           // ns * 1e4, rounded
        4'd5: bin_in = passes;
        4'd6: bin_in = errors;
        4'd7: bin_in = last_errors;
        4'd8: bin_in = {24'd0, off_abs};
        4'd9: bin_in = first_pass;
        4'd10: bin_in = w_low + 32'd500;               // ns * 1e4, rounded to 0.1
        4'd11: bin_in = w_cyc + 32'd500;
        4'd12: bin_in = r_low + 32'd500;
        4'd13: bin_in = r_cyc + 32'd500;
        4'd14: bin_in = r_first + 32'd5000;            // ns * 1e5
        5'd15: bin_in = w_mb;                          // MB/s * 10
        default: bin_in = r_mb;
        endcase
    end


    always @(posedge clk) begin
        integer i;
        reg [39:0] t;
        if (bstep == 6'd0) begin
            bsh <= bin_in;
            bacc <= 40'd0;
            bstep <= 6'd1;
        end else if (bstep <= 6'd32) begin
            t = bacc;
            for (i = 0; i < 10; i = i + 1) begin
                if (t[4*i +: 4] >= 4'd5) t[4*i +: 4] = t[4*i +: 4] + 4'd3;
            end
            bacc <= {t[38:0], bsh[31]};
            bsh <= {bsh[30:0], 1'b0};
            bstep <= bstep + 1'd1;
        end else begin
            bcd[bsel] <= bacc;
            bsel <= bsel == NBIN - 1 ? 5'd0 : bsel + 1'd1;
            bstep <= 6'd0;
        end
    end

    // ------------------------------------------------ fields
    reg [4*NVAL-1:0] vals;
    reg [NVAL-1:0] vblk;
    reg [8*NDCH-1:0] dch;
    reg [NDCH-1:0] dred;

    function automatic [7:0] bcd2(input [6:0] v);
        reg [6:0] tens;
        reg [6:0] ones;
        begin
            tens = v / 7'd10;
            ones = v % 7'd10;
            bcd2 = {tens[3:0], ones[3:0]};
        end
    endfunction

    wire [7:0] k_bcd = bcd2({2'b00, k});
    wire [7:0] bl_bcd = bl == 5'd16 ? 8'h16 : {3'd0, bl};
    wire have_eye = cal_st == 3'd2 || cal_st == 3'd4;
    wire anyerr = errors != 32'd0;

    // a field of N nibbles at P, most significant first
    `define PUTH(P,N,V) for (i = 0; i < (N); i = i + 1) vals[4*((P)+i) +: 4] = (V) >> (4*((N)-1-i));
    // N decimal digits with leading zeros blanked (the last one always shown)
    `define PUTD(P,N,V) begin lz = 1'b1; for (i = 0; i < (N); i = i + 1) begin nv = (V) >> (4*((N)-1-i)); vals[4*((P)+i) +: 4] = nv; if (nv != 4'd0 || i == (N)-1) lz = 1'b0; vblk[(P)+i] = lz; end end
    // a string of exactly N characters at P
    `define PUTS(P,N,S,RED) for (i = 0; i < (N); i = i + 1) begin dch[8*((P)+i) +: 8] = (S) >> (8*((N)-1-i)); dred[(P)+i] = (RED); end
    // blank N nibbles at P
    `define BLKH(P,N) for (i = 0; i < (N); i = i + 1) vblk[(P)+i] = 1'b1;

    always @(*) begin
        integer i;
        reg lz;
        reg [3:0] nv;
        vals = '0;
        vblk = '0;
        dch = {NDCH{8'h20}};
        dred = '0;

        `PUTD(H_RQ, 3, rq[15:4])
        `PUTH(H_RQD, 1, rq[3:0])
        `PUTD(H_MHZ, 3, mhz_bcd[15:4])
        `PUTH(H_MHZD, 1, mhz_bcd[3:0])
        `PUTD(H_K, 2, k_bcd)
        `PUTH(H_ST, 3, st_bcd)
        `PUTD(H_GAP, 2, bcd2({1'b0, gap}))
        `PUTD(H_GNS, 3, bcd[4][27:16])
        `PUTH(H_GNSD, 1, bcd[4][15:12])
        `PUTD(H_BL, 2, bl_bcd)
        `PUTD(H_ES, 2, bcd[0][27:20])
        `PUTH(H_ESD, 2, bcd[0][19:12])
        `PUTD(H_EE, 2, bcd[1][27:20])
        `PUTH(H_EED, 2, bcd[1][19:12])
        `PUTD(H_EW, 2, bcd[2][27:20])
        `PUTH(H_EWD, 2, bcd[2][19:12])
        `PUTD(H_CP, 2, bcd[3][27:20])
        `PUTH(H_CPD, 2, bcd[3][19:12])
        `PUTD(H_OFF, 3, bcd[8][11:0])
        `PUTH(H_PROG, 2, progress)
        `PUTD(H_PASS, 10, bcd[5])
        `PUTD(H_ERR, 10, bcd[6])
        `PUTD(H_LERR, 10, bcd[7])
        `PUTD(H_FP, 10, bcd[9])
        `PUTD(H_WL, 4, bcd[10][31:16])
        `PUTH(H_WLD, 1, bcd[10][15:12])
        `PUTD(H_WC, 4, bcd[11][31:16])
        `PUTH(H_WCD, 1, bcd[11][15:12])
        `PUTD(H_RL, 4, bcd[12][31:16])
        `PUTH(H_RLD, 1, bcd[12][15:12])
        `PUTD(H_RC, 4, bcd[13][31:16])
        `PUTH(H_RCD, 1, bcd[13][15:12])
        `PUTD(H_RF, 3, bcd[14][31:20])
        `PUTH(H_RFD, 1, bcd[14][19:16])
        `PUTD(H_WM, 3, bcd[15][15:4])
        `PUTH(H_WMD, 1, bcd[15][3:0])
        `PUTD(H_RM, 3, bcd[16][15:4])
        `PUTH(H_RMD, 1, bcd[16][3:0])
        `PUTH(H_BAD, 4, badbits)
        `PUTH(H_FA, 6, {1'b0, first_addr, 1'b0})
        `PUTH(H_FE, 4, first_exp)
        `PUTH(H_FG, 4, first_got)
        `PUTH(H_TMIN, 4, t_min)
        `PUTH(H_TSEC, 2, t_sec)
        if (!have_err) begin
            `BLKH(H_FA, 6)
            `BLKH(H_FE, 4)
            `BLKH(H_FG, 4)
            `BLKH(H_FP, 10)
        end
        if (!have_eye) begin
            `BLKH(H_ES, 2)
            `BLKH(H_ESD, 2)
            `BLKH(H_EE, 2)
            `BLKH(H_EED, 2)
            `BLKH(H_EW, 2)
            `BLKH(H_EWD, 2)
            `BLKH(H_CP, 2)
            `BLKH(H_CPD, 2)
        end
        if (!running) begin
            `BLKH(H_PROG, 2)
        end


        if (pll_err) begin
            `PUTS(D_CALST, 8, "PLL ERR ", 1'b1)
        end else if (cal_st == 3'd1) begin
            `PUTS(D_CALST, 8, "SCANNING", 1'b0)
        end else if (cal_st == 3'd2) begin
            `PUTS(D_CALST, 8, "OK      ", 1'b0)
        end else if (cal_st == 3'd3) begin
            `PUTS(D_CALST, 8, "NO EYE  ", 1'b1)
        end else if (cal_st == 3'd4) begin
            `PUTS(D_CALST, 8, "MOVING  ", 1'b0)
        end else begin
            `PUTS(D_CALST, 8, "INIT    ", 1'b0)
        end

        if (offset < 0) begin
            `PUTS(D_OFFS, 1, "-", 1'b0)
        end else begin
            `PUTS(D_OFFS, 1, "+", 1'b0)
        end

        if (!running) begin
            `PUTS(D_TST, 5, "STOP ", 1'b0)
        end else if (test_rd) begin
            `PUTS(D_TST, 5, "READ ", 1'b0)
        end else begin
            `PUTS(D_TST, 5, "WRITE", 1'b0)
        end

        if (anyerr) begin
            `PUTS(D_RES, 5, "FAIL ", 1'b1)
        end else if (passes != 32'd0) begin
            `PUTS(D_RES, 5, "OK   ", 1'b0)
        end else begin
            `PUTS(D_RES, 5, "...  ", 1'b0)
        end
    end

    // ------------------------------------------------ stage 0: counters
    reg [9:0] hc = 10'd0;
    reg [9:0] vc = 10'd0;
    reg [3:0] cx = 4'd0;
    reg [5:0] col = 6'd0;
    reg [3:0] cy = 4'd0;
    reg [4:0] row = 5'd0;

    always @(posedge clk) begin
        if (hc == HTOT - 1) begin
            hc <= 10'd0;
            vc <= vc == VTOT - 1 ? 10'd0 : vc + 1'd1;
        end else begin
            hc <= hc + 1'd1;
        end

        if (hc == XOFF - 1) begin
            cx <= 4'd0;
            col <= 6'd0;
        end else if (cx == 4'd11) begin
            cx <= 4'd0;
            col <= col + 1'd1;
        end else begin
            cx <= cx + 1'd1;
        end

        if (hc == HTOT - 1) begin
            if (vc == VTOT - 1) begin
                cy <= 4'd0;
                row <= 5'd0;
            end else if (cy == 4'd15) begin
                cy <= 4'd0;
                row <= row + 1'd1;
            end else begin
                cy <= cy + 1'd1;
            end
        end
    end

    wire act0 = hc < HACT && vc < VACT;
    wire in0 = hc >= XOFF && col < 6'd53 && row < 5'd30;
    wire hs0 = hc >= HACT + HFP && hc < HACT + HFP + HSW;
    wire vs0 = vc >= VACT + VFP && vc < VACT + VFP + VSW;

    // eye graph: x position, ns ticks (96.45 ps per pixel), phase step index
    wire [9:0] gxp = hc - GX0;
    wire [26:0] gxr = gxp * res;
    wire [9:0] gx0 = gxr[25:16];
    wire ing0 = hc >= GX0 && gx0 < npts;
    reg [16:0] nacc;
    reg [3:0] ns5;
    reg tick0;
    reg tick5_0;
    always @(posedge clk) begin
        if (hc == GX0 - 1) begin
            nacc <= 17'd0;
            ns5 <= 4'd0;
        end else if (nacc + 17'd9645 >= 17'd100000) begin
            nacc <= nacc + 17'd9645 - 17'd100000;
            ns5 <= ns5 == 4'd4 ? 4'd0 : ns5 + 1'd1;
        end else begin
            nacc <= nacc + 17'd9645;
        end
    end
    always @(*) begin
        tick0 = hc == GX0 || (hc > GX0 && nacc + 17'd9645 >= 17'd100000);
        tick5_0 = tick0 && (hc == GX0 || ns5 == 4'd4);
    end
    always @(posedge clk) eye_addr <= gx0;

    // ------------------------------------------------ stage 1: template ROM
    wire [8:0] code1;
    screen_rom scr(
        .clk(clk),
        .row(row),
        .col(col),
        .code(code1)
    );

    reg [3:0] cx1;
    reg [3:0] cy1;
    reg a1, i1, h1, v1, hb1, vb1;
    reg g1, t1, t51, c1, p1;
    reg [9:0] vy1;

    reg [6:0] ch2;
    reg [1:0] col2;
    reg blk2;
    reg [3:0] cx2;
    reg [3:0] cy2;
    reg a2, i2, h2, v2, hb2, vb2;
    reg g2, t2, t52, c2, p2;
    reg [9:0] vy2;

    always @(posedge clk) begin
        {cx1, cy1, a1, i1, h1, v1, hb1, vb1} <= {cx, cy, act0, in0, hs0, vs0, hc >= HACT, vc >= VACT};
        {g1, t1, t51, c1, p1, vy1} <= {ing0, tick0, tick5_0, ing0 && gx0 == cap_pt, ing0 && is_per(gx0), vc};

        {cx2, cy2, a2, i2, h2, v2, hb2, vb2} <= {cx1, cy1, a1, i1, h1, v1, hb1, vb1};
        {g2, t2, t52, c2, p2, vy2} <= {g1, t1, t51, c1, p1, vy1};
        blk2 <= 1'b0;
        if (code1[8]) begin
            ch2 <= vals[4*code1[7:0] +: 4] < 4'd10 ? 7'h30 + vals[4*code1[7:0] +: 4] : 7'h37 + vals[4*code1[7:0] +: 4];
            blk2 <= vblk[code1[7:0]];
            col2 <= 2'd1;
        end else if (code1 < 9'h20 && code1 != 9'h00) begin
            ch2 <= dch[8*(code1[4:0] - 5'd1) +: 7];
            col2 <= dred[code1[4:0] - 5'd1] ? 2'd3 : 2'd2;
        end else begin
            ch2 <= code1[6:0];
            col2 <= 2'd0;
        end
    end

    // period boundaries of the eye graph (every 8k points)
    function automatic is_per(input [9:0] x);
        integer j;
        begin
            is_per = 1'b0;
            for (j = 1; j < 4; j = j + 1) begin
                if (x == j * {k, 3'b000}) is_per = 1'b1;
            end
        end
    endfunction

    // ------------------------------------------------ stage 3: font
    wire [3:0] gy = cy2 - 4'd1;
    wire [4:0] bits3;
    font_rom fnt(
        .clk(clk),
        .ch(blk2 ? 7'h20 : ch2),
        .row(gy[3:1]),
        .bits(bits3)
    );

    reg [3:0] cx3;
    reg [3:0] cy3;
    reg a3, i3, h3, v3, hb3, vb3;
    reg g3, t3, t53, c3, p3;
    reg [1:0] e3;
    reg [9:0] vy3;
    reg [1:0] col3;
    always @(posedge clk) begin
        {cx3, cy3, a3, i3, h3, v3, hb3, vb3} <= {cx2, cy2, a2, i2, h2, v2, hb2, vb2};
        {g3, t3, t53, c3, p3, vy3, col3} <= {g2, t2, t52, c2, p2, vy2, col2};
        e3 <= eye_q;                   // RAM read two clocks after the address
    end

    wire gyok = cy3 >= 4'd1 && cy3 <= 4'd14;
    wire [2:0] gxx = cx3[3:1];
    wire pix = gyok && cx3 < 4'd10 && bits3[3'd4 - gxx];
    wire strip = g3 && vy3 >= GY0 && vy3 < GY1;
    wire tick = g3 && t3 && vy3 >= GY1 && vy3 < (t53 ? GY2 : GY1 + 5);
    wire mark = c3 && vy3 >= GY0 - 4 && vy3 < GY2;

    // ------------------------------------------------ stage 4: pixel
    always @(posedge clk) begin
        hs <= ~h3;
        vs <= ~v3;
        hblank <= hb3;
        vblank <= vb3;
        if (!a3) begin
            {r, g, b} <= 24'd0;
        end else if (mark) begin
            {r, g, b} <= {8'd255, 8'd255, 8'd255};
        end else if (strip) begin
            case (e3)
            2'd1: {r, g, b} <= p3 ? {8'd0, 8'd160, 8'd0} : {8'd0, 8'd220, 8'd0};
            2'd2: {r, g, b} <= {8'd230, 8'd200, 8'd0};
            2'd3: {r, g, b} <= p3 ? {8'd100, 8'd0, 8'd0} : {8'd160, 8'd0, 8'd0};
            default: {r, g, b} <= {8'd60, 8'd60, 8'd80};
            endcase
        end else if (tick) begin
            {r, g, b} <= {8'd200, 8'd200, 8'd200};
        end else if (i3 && pix) begin
            case (col3)
            2'd0: {r, g, b} <= {8'd200, 8'd200, 8'd200};
            2'd1: {r, g, b} <= {8'd255, 8'd255, 8'd0};
            2'd2: {r, g, b} <= {8'd0, 8'd255, 8'd0};
            default: {r, g, b} <= {8'd255, 8'd64, 8'd64};
            endcase
        end else begin
            {r, g, b} <= {8'd0, 8'd0, 8'd40};
        end
    end

endmodule
