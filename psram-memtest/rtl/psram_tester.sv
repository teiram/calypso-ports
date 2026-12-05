//============================================================================
//  PSRAM tester: read capture eye scan, then full chip pattern test
//
//  Eye scan: 64 words are written, then read back at every capture point
//  t = lat * T + phi, lat 0..3 and phi in steps of 1/8 of the VCO period
//  (8 * k steps per period: phase steps of the PLL, one per position). Each
//  point is classed as pass / some errors / all wrong and written to the eye
//  RAM (index lat * 8k + phi). The capture point is set to the middle of the
//  longest run of passing points, plus `offset` steps.
//
//  Test: every pass writes the whole chip (4M words) with a pseudo random
//  sequence (xorshift32, a new seed each pass) or with the address, then
//  reads it all back and compares. Operations go back to back: CE# high
//  `gap` clocks between them, `bl` words each.
//
//  Settings changes restart the test; `recal` repeats the eye scan.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//============================================================================

module psram_tester #(
    parameter AW = 22                 // test size: 2^AW words (22 = 8MB)
)(
    input             clk,
    input             rst,

    input       [4:0] k,              // PLL divider: 8 * k phase steps per period

    // settings, from another clock domain (applied when stable)
    input       [5:0] s_gap,
    input       [4:0] s_bl,
    input signed [7:0] s_offset,      // capture point offset, steps
    input             s_recal,        // toggle: eye scan again
    input             s_restart,      // toggle: test from the start

    // controller
    input             ready,
    input             idle,
    output reg        req = 1'b0,
    output reg        we,
    output reg [21:0] waddr,
    input             take,
    output     [15:0] wdata,
    input             wnext,
    input      [15:0] rdata,
    input             rvalid,
    output reg  [5:0] gap,
    output reg  [1:0] lat,
    output reg  [1:0] csel,           // capture handoff: 0 rising, 1 falling, 2 falling then rising
    output reg  [4:0] bl,

    // PLL phase steps of clk_cap
    output reg        step_req = 1'b0,
    input             step_ack,       // from pll_ctrl, not synchronized

    // eye RAM (2 bits: 0 not tested, 1 pass, 2 some errors, 3 all wrong)
    output reg        eye_we = 1'b0,
    output reg  [9:0] eye_addr,
    output reg  [1:0] eye_data,

    // results (read from another clock domain: display only)
    output reg  [2:0] cal_st = 3'd0,  // 0 init, 1 scanning, 2 ok, 3 no eye, 4 moving
    output reg  [9:0] npts,           // eye points: 4 * 8k
    output reg  [9:0] eye_start,
    output reg  [9:0] eye_len,
    output reg  [9:0] cap_pt,         // capture point in use
    output reg        test_rd,        // 0 writing, 1 reading
    output     [7:0] progress,
    output reg [31:0] passes,
    output reg [31:0] errors,         // words read wrong (saturates)
    output reg [31:0] last_errors,    // words read wrong in the last complete pass
    output reg [15:0] badbits,
    output reg        have_err,
    output reg [21:0] first_addr,
    output reg [15:0] first_exp,
    output reg [15:0] first_got,
    output reg [31:0] first_pass      // pass of the first error, from 1
);

localparam [21:0] CAL_BASE  = 22'h3FFF00;   // word address of the eye scan block
localparam [31:0] CAL_SEED  = 32'h2545F491;
localparam [31:0] SEED      = 32'h1F3D5B79;
localparam [21:0] AMASK     = 22'h3FFFFF >> (22 - AW);

// ------------------------------------------------------------ settings in
reg   [5:0] g1, g2;
reg   [4:0] b1, b2;
reg         rc1, rc2, rs1, rs2;
reg   [7:0] o1, o2;
reg         sack1, sack2;
always @(posedge clk) begin
    {g1, b1, o1, rc1, rs1, sack1} <= {s_gap, s_bl, s_offset, s_recal, s_restart, step_ack};
    {g2, b2, o2, rc2, rs2, sack2} <= {g1, b1, o1, rc1, rs1, sack1};
end

reg   [5:0] gap_t;
reg   [4:0] bl_t;
reg signed [7:0] offset;
reg         rc_l, rs_l;
wire        set_chg = {g2, b2, o2} != {gap_t, bl_t, offset};
reg   [2:0] chg_cnt;

// ------------------------------------------------------------ patterns
function automatic [31:0] xs32(input [31:0] x);
    reg [31:0] t;
    begin
        t = x ^ (x << 13);
        t = t ^ (t >> 17);
        xs32 = t ^ (t << 5);
    end
endfunction

reg  [31:0] lw, lr;               // write / read generators
reg  [21:0] wa, ra;               // word index of the next write data / read result
wire [15:0] pw  = lw[31:16] ^ lw[15:0];   // write data
wire [15:0] pr  = lr[31:16] ^ lr[15:0];   // expected read data
assign wdata    = pw;
assign progress = test_rd ? ra[21:14] : wa[21:14];

// ------------------------------------------------------------ state machine
typedef enum bit [4:0] {
    S_INIT, S_CAL_WR, S_CAL_WRW, S_CAL_PT, S_CAL_RD, S_CAL_RDW, S_CAL_REC,
    S_STEP, S_STEPW, S_SCAN, S_SCAN2, S_SET, S_CLAMP, S_DIV, S_MOVE, S_MOVEW,
    S_T_START, S_T_WR, S_T_WRW, S_T_RD, S_T_RDW, S_NOEYE, S_CHG
} st_t;

st_t        st = S_INIT;
reg   [6:0] n;                    // words in the eye scan batch
reg   [6:0] nerr;
reg   [6:0] nrx;
reg   [8:0] p, p_tgt;             // current / target phase (steps)
reg   [8:0] per;                  // steps per period: 8k
reg   [8:0] per_q1;
reg   [8:0] per_q3;
reg   [9:0] npts_m1;
reg   [9:0] per3m1;               // 3 * per - 1
reg   [9:0] idx, run_s, run_l;
reg   [9:0] tgt;
reg  [31:0] perr;                 // errors in this pass
reg   [1:0] scan_ph;
reg         pass_b;
reg         ca_v = 1'b0;
reg  [15:0] ca_got, ca_exp;
reg  [21:0] ca_addr;
reg         ca_cal;
reg         cb_v = 1'b0;
reg         cb_mm;
reg  [15:0] cb_bad, cb_got, cb_exp;
reg  [21:0] cb_addr;
reg         cb_cal;
wire        cmp_busy = rvalid | ca_v | cb_v;
reg  [21:0] end_addr;             // last burst address of the test
// quiet: no operation in the controller. idle is taken one clock late, so
// it only counts 3 clocks after the last request (it can only rise then)
reg   [1:0] qcnt = 2'd0;
reg         idle_r = 1'b0;
wire        quiet = qcnt == 2'd3 && idle_r;
always @(posedge clk) begin
    idle_r <= idle;
    if (req || take) qcnt <= 2'd0;
    else if (qcnt != 2'd3) qcnt <= qcnt + 1'd1;
end
reg         at_end;               // waddr == end_addr (waddr changes far apart)
always @(posedge clk) at_end <= waddr == end_addr;
reg         scan_last;
reg signed [11:0] t_sum;
st_t        after_step;

// pass RAM: one bit per eye point, read back for the longest run
reg         pass_ram [0:1023];
reg         pass_q;
reg   [9:0] pass_ra;
reg         pass_we;
reg   [9:0] pass_wa;
reg         pass_wd;
always @(posedge clk) begin
    if (pass_we) pass_ram[pass_wa] <= pass_wd;
    pass_q <= pass_ram[pass_ra];
end

always @(posedge clk) begin
    eye_we  <= 1'b0;
    pass_we <= 1'b0;

    // results: one per rvalid, in order; compared in two more clocks
    ca_v <= 1'b0;
    if (rvalid) begin
        lr      <= xs32(lr);
        ra      <= ra + 1'd1;
        nrx     <= nrx + 1'd1;
        ca_v    <= 1'b1;
        ca_got  <= rdata;
        ca_exp  <= pr;
        ca_addr <= ra;
        ca_cal  <= st == S_CAL_RD || st == S_CAL_RDW;
    end
    cb_v    <= ca_v;
    cb_mm   <= ca_got != ca_exp;
    cb_bad  <= ca_got ^ ca_exp;
    cb_got  <= ca_got;
    cb_exp  <= ca_exp;
    cb_addr <= ca_addr;
    cb_cal  <= ca_cal;
    if (cb_v && cb_mm) begin
        if (cb_cal)
            nerr <= nerr + 1'd1;
        else begin
            if (~&errors) errors <= errors + 1'd1;
            if (~&perr) perr <= perr + 1'd1;
            badbits <= badbits | cb_bad;
            if (!have_err) begin
                have_err   <= 1'b1;
                first_addr <= cb_addr;
                first_exp  <= cb_exp;
                first_got  <= cb_got;
                first_pass <= passes + 1'd1;
            end
        end
    end
    if (wnext) begin
        lw <= xs32(lw);
        wa <= wa + 1'd1;
    end

    if (rst) begin
        st       <= S_INIT;
        cal_st   <= 3'd0;
        req      <= 1'b0;
        p        <= 9'd0;
        passes   <= 32'd0;
        errors   <= 32'd0;
        last_errors <= 32'd0;
        badbits  <= 16'd0;
        have_err <= 1'b0;
        test_rd  <= 1'b0;
        rc_l     <= rc2;
        rs_l     <= rs2;
        gap_t    <= g2;
        bl_t     <= b2;
        offset   <= o2;
        chg_cnt  <= 3'd0;
        per      <= {k, 3'b000};
        per_q1   <= {2'b00, k, 1'b0};             // per / 4
        per_q3   <= {k, 3'b000} - {2'b00, k, 1'b0}; // 3 per / 4
        npts     <= {k, 5'b00000};
        npts_m1  <= {k, 5'b00000} - 1'd1;
        per3m1   <= {k, 4'b0000} + {k, 3'b000} - 1'd1;
        eye_len  <= 10'd0;
        eye_start <= 10'd0;
        cap_pt   <= 10'd0;
        lat      <= 2'd0;
        csel     <= 2'd0;
    end else case (st)

    // wait for the controller and for a step left pending by a reset
    S_INIT: begin
        gap <= 6'd4;                  // >= 18 ns up to 216 MHz
        bl  <= 5'd1;
        idx <= 10'd0;
        if (ready && sack2 == step_req) begin
            cal_st <= 3'd1;
            lw     <= CAL_SEED;
            wa     <= 22'd0;
            waddr  <= CAL_BASE;
            n      <= 7'd0;
            we     <= 1'b1;
            req    <= 1'b1;
            st     <= S_CAL_WR;
        end
    end

    // eye scan block: 64 single word writes
    S_CAL_WR: if (take) begin
        waddr <= waddr + 1'd1;
        n     <= n + 1'd1;
        if (n == 7'd63) begin
            req <= 1'b0;
            st  <= S_CAL_WRW;
        end
    end
    // the scan starts at phase 0: step round to it if the capture point
    // was moved (8k steps make a period)
    S_CAL_WRW: if (quiet) begin
        idx <= 10'd0;
        lat <= 2'd0;
        if (p == 9'd0) begin
            st <= S_CAL_PT;
        end else begin
            after_step <= S_CAL_WRW;
            st         <= S_STEP;
        end
    end

    // a point: lat = idx / per, phi = p
    S_CAL_PT: begin
        csel   <= p < per_q1 ? 2'd2 : p < per_q3 ? 2'd0 : 2'd1;
        lr     <= CAL_SEED;
        ra     <= 22'd0;
        nerr   <= 7'd0;
        nrx    <= 7'd0;
        n      <= 7'd0;
        waddr  <= CAL_BASE;
        we     <= 1'b0;
        req    <= 1'b1;
        st     <= S_CAL_RD;
    end
    S_CAL_RD: if (take) begin
        waddr <= waddr + 1'd1;
        n     <= n + 1'd1;
        if (n == 7'd63) begin
            req <= 1'b0;
            st  <= S_CAL_RDW;
        end
    end
    S_CAL_RDW: if (quiet && !cmp_busy) st <= S_CAL_REC;
    S_CAL_REC: begin
        eye_we   <= 1'b1;
        eye_addr <= idx;
        eye_data <= nerr == 7'd0 ? 2'd1 : nerr == 7'd64 ? 2'd3 : 2'd2;
        pass_we  <= 1'b1;
        pass_wa  <= idx;
        pass_wd  <= nerr == 7'd0;
        if (lat != 2'd3) begin
            lat <= lat + 1'd1;
            idx <= idx + per;
            st  <= S_CAL_PT;
        end else begin
            lat        <= 2'd0;
            idx        <= idx - per3m1;     // back to lat 0, next phi
            after_step <= (p == per - 1'd1) ? S_SCAN : S_CAL_PT;
            st         <= S_STEP;
        end
    end

    // one phase step of clk_cap
    S_STEP: if (quiet) begin
        step_req <= ~step_req;
        st       <= S_STEPW;
    end
    S_STEPW: if (sack2 == step_req) begin
        p  <= (p == per - 1'd1) ? 9'd0 : p + 1'd1;
        st <= after_step;
    end

    // longest run of passing points
    S_SCAN: begin
        pass_ra   <= 10'd0;
        idx       <= 10'd0;
        run_l     <= 10'd0;
        eye_len   <= 10'd0;
        scan_ph   <= 2'd0;
        scan_last <= 1'b0;
        st        <= S_SCAN2;
    end
    // three clocks per point: 0 keeps the longest run so far (pass_q
    // follows pass_ra), 1 takes the bit of idx, 2 counts the run
    S_SCAN2: begin
        scan_ph <= scan_ph == 2'd2 ? 2'd0 : scan_ph + 1'd1;
        case (scan_ph)
        2'd0: begin
            if (run_l > eye_len) begin
                eye_len   <= run_l;
                eye_start <= run_s;
            end
            if (scan_last) st <= S_SET;
        end
        2'd1: pass_b <= pass_q;
        default: begin
            if (pass_b) begin
                if (run_l == 10'd0) run_s <= idx;
                run_l <= run_l + 1'd1;
            end else
                run_l <= 10'd0;
            scan_last <= idx == npts_m1;
            idx       <= idx + 1'd1;
            pass_ra   <= idx + 1'd1;
        end
        endcase
    end

    // capture point = middle of the eye + offset
    S_SET: begin
        if (eye_len == 10'd0) begin
            cal_st <= 3'd3;
            st     <= S_NOEYE;
        end else begin
            t_sum <= $signed({2'b00, eye_start}) + $signed({3'b000, eye_len[9:1]}) + offset;
            lat   <= 2'd0;
            st    <= S_CLAMP;
        end
    end
    S_CLAMP: begin
        if (t_sum < 0) tgt <= 10'd0;
        else if (t_sum >= $signed({2'b00, npts})) tgt <= npts - 1'd1;
        else tgt <= t_sum[9:0];
        st <= S_DIV;
    end
    S_DIV: begin                      // lat = tgt / per, p_tgt = tgt % per
        if (tgt >= {1'b0, per}) begin
            tgt <= tgt - per;
            lat <= lat + 1'd1;
        end else begin
            p_tgt <= tgt[8:0];
            st    <= S_MOVE;
        end
    end
    S_MOVE: begin
        cap_pt <= lat * per + p_tgt;
        if (p == p_tgt) begin
            csel   <= p < per_q1 ? 2'd2 : p < per_q3 ? 2'd0 : 2'd1;
            cal_st <= 3'd2;
            st     <= S_T_START;
        end else begin
            after_step <= S_MOVE;
            st         <= S_STEP;
        end
    end

    S_NOEYE: ;

    // ---------------------------------------------------------------- test
    S_T_START: begin
        gap     <= gap_t;
        bl      <= bl_t;
        lw      <= SEED ^ {passes[15:0], ~passes[15:0]} ^ 32'h9E3779B9;
        lr      <= SEED ^ {passes[15:0], ~passes[15:0]} ^ 32'h9E3779B9;
        wa      <= 22'd0;
        ra      <= 22'd0;
        waddr   <= 22'd0;
        end_addr <= (AMASK - {17'd0, bl_t} + 1'd1) & AMASK;
        perr    <= 32'd0;
        we      <= 1'b1;
        req     <= 1'b1;
        test_rd <= 1'b0;
        st      <= S_T_WR;
    end
    S_T_WR: if (take) begin
        waddr <= waddr + bl;
        if (at_end) begin
            req <= 1'b0;
            st  <= S_T_WRW;
        end
    end
    S_T_WRW: if (quiet) begin
        waddr   <= 22'd0;
        we      <= 1'b0;
        req     <= 1'b1;
        test_rd <= 1'b1;
        st      <= S_T_RD;
    end
    S_T_RD: if (take) begin
        waddr <= waddr + bl;
        if (at_end) begin
            req <= 1'b0;
            st  <= S_T_RDW;
        end
    end
    S_T_RDW: if (quiet && !cmp_busy) begin
        passes      <= passes + 1'd1;
        last_errors <= perr;
        st          <= S_T_START;
    end


    // new settings: back to the test (or to the eye scan)
    S_CHG: if (quiet && !cmp_busy) begin
        passes   <= 32'd0;
        errors   <= 32'd0;
        last_errors <= 32'd0;
        badbits  <= 16'd0;
        have_err <= 1'b0;
        st       <= cal_st == 3'd2 ? S_SET : S_INIT;
        if (cal_st == 3'd2) cal_st <= 3'd4;
    end

    default: st <= S_INIT;
    endcase

    // settings changes, when the test runs (or no eye was found)
    if (!rst && (st == S_T_WR || st == S_T_WRW || st == S_T_RD || st == S_T_RDW || st == S_NOEYE)) begin
        if (set_chg || rs_l != rs2 || rc_l != rc2) begin
            chg_cnt <= chg_cnt + 1'd1;
            if (chg_cnt == 3'd7) begin
                gap_t   <= g2;
                bl_t    <= b2;
                offset  <= o2;
                rs_l    <= rs2;
                if (rc_l != rc2 || st == S_NOEYE) begin
                    rc_l   <= rc2;
                    cal_st <= 3'd0;
                end
                req     <= 1'b0;
                chg_cnt <= 3'd0;
                st      <= S_CHG;
            end
        end else
            chg_cnt <= 3'd0;
    end
end

endmodule
