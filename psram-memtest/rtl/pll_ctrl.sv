//============================================================================
//  Run time control of the PSRAM PLL (Cyclone 10 LP / IV E)
//
//  - Frequency: rewrites the M counter (VCO = 12 MHz * m: 1296, 1200 or
//    1152 MHz) and the C0, C1 and C2 dividers through the scan chain (clk =
//    VCO / k). The current chain is read first and only those counters
//    change, so the loop filter and charge pump settings chosen by the fitter
//    (for m = 108) are kept. The chain is checked (M = 96, 100 or 108)
//    before writing. The PLL is reset afterwards, so the counters restart in
//    phase.
//  - Phase: steps C1 (read capture clock) forward by 1/8 of the VCO period
//    (96-109 ps); 8 * k steps make a whole period.
//
//  Scan chain bit n (0..143) is the one shifted out n-th: it is bit 142-n
//  of the simulation model (-1..142). Counter Ci starts at model bit
//  53 + 18 * i: bypass, high[7:0], odd, low[7:0].
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//============================================================================

module pll_ctrl (
    input             clk,            // also the PLL scanclk

    input       [6:0] m,              // VCO = 12 MHz * m: 96, 100 or 108 (1152-1296 MHz)
    input       [4:0] k,              // divider for C0, C1 and C2 (8..31)
    input signed [2:0] duty,          // C2 high time: 50% + duty VCO cycles (-2..2)
    input             cfg_req,        // toggle: set the divider to k
    output reg        cfg_ack = 1'b0, // toggle: equals cfg_req when done
    output reg        cfg_err = 1'b0, // the chain read back was not the expected one

    input             step_req,       // toggle (any clock domain): one phase step of C1
    output reg        step_ack = 1'b0,

    output reg        pll_areset = 1'b0,
    output reg        scanclkena = 1'b0,
    output reg        scandata = 1'b0,
    input             scandataout,
    output reg        configupdate = 1'b0,
    input             scandone,
    output      [2:0] phasecounterselect,
    output            phaseupdown,
    output reg        phasestep = 1'b0,
    input             phasedone,
    input             locked
);

assign phasecounterselect = 3'b011;   // physical C1 (counter order preserved)
assign phaseupdown = 1'b1;

// model bit b of the chain is read/written at shift n = 142 - b
function automatic integer pos(input integer b);
    pos = 142 - b;
endfunction

reg  [143:0] chain;                   // chain[n] = n-th bit shifted out / in
reg    [7:0] n;
reg    [3:0] state = 4'd0;
reg    [7:0] tmo;
reg    [2:0] step_s = 3'b000;
reg    [1:0] cfg_s = 2'b00;
reg    [1:0] done_s, sdone_s, lock_s;
reg    [4:0] k_l;
reg    [6:0] m_l;
reg signed [2:0] duty_l;
reg          seen_low;
reg          restore;                 // writing back the chain read, no update

always @(posedge clk) begin
    step_s  <= {step_s[1:0], step_req};
    cfg_s   <= {cfg_s[0], cfg_req};
    done_s  <= {done_s[0], phasedone};
    sdone_s <= {sdone_s[0], scandone};
    lock_s  <= {lock_s[0], locked};
end

// counter fields of the chain (n indexes)
function automatic [143:0] set_c(input [143:0] c, input integer i, input [4:0] kk, input signed [2:0] d);
    integer b, j;
    reg [7:0] hi, lo;
    begin
        hi = ((kk + 1) >> 1) + {{5{d[2]}}, d};
        lo = (kk >> 1) - {{5{d[2]}}, d};
        b = 53 + 18 * i;
        c[pos(b)] = 1'b0;                              // bypass
        for (j = 1; j <= 8; j = j + 1) c[pos(b + j)] = hi[8 - j];
        c[pos(b + 9)] = kk[0];                         // odd
        for (j = 10; j <= 17; j = j + 1) c[pos(b + j)] = lo[17 - j];
        set_c = c;
    end
endfunction

// M counter: model bits 35 (bypass), 36..43 high, 44 odd, 45..52 low
function automatic [17:0] get_m(input [143:0] c);
    integer j;
    begin
        for (j = 0; j < 18; j = j + 1) get_m[17 - j] = c[pos(35 + j)];
    end
endfunction

// M counter fields for an even m
function automatic [143:0] set_m(input [143:0] c, input [6:0] mm);
    integer j;
    reg [17:0] f;
    begin
        f = {1'b0, 2'b00, mm[6:1], 1'b0, 2'b00, mm[6:1]};
        for (j = 0; j < 18; j = j + 1) c[pos(35 + j)] = f[17 - j];
        set_m = c;
    end
endfunction

// a chain read right has one of the M values this controller writes
function automatic m_ok(input [17:0] f);
    m_ok = f[17] == 1'b0 && f[8] == 1'b0 && f[16:9] == f[7:0] &&
           (f[7:0] == 8'd54 || f[7:0] == 8'd50 || f[7:0] == 8'd48);
endfunction

always @(posedge clk) begin
    configupdate <= 1'b0;
    case (state)
    4'd0: begin
        scanclkena <= 1'b0;
        phasestep  <= 1'b0;
        tmo        <= 8'd0;
        if (cfg_s[1] != cfg_ack && lock_s[1]) begin
            k_l        <= k;
            m_l        <= m;
            duty_l     <= duty;
            n          <= 8'd0;
            scanclkena <= 1'b1;
            state      <= 4'd2;
        end else if (step_s[2] != step_ack && lock_s[1] && done_s[1]) begin
            seen_low <= 1'b0;
            state    <= 4'd8;
        end
    end

    // read the chain: the first bit is on scandataout one clock after
    // scanclkena rises, the next ones one clock after each shift
    4'd2: begin
        chain <= {scandataout, chain[143:1]};
        n     <= n + 1'd1;
        if (n == 8'd143) begin
            scanclkena <= 1'b0;
            state      <= 4'd3;
        end
    end
    4'd3: begin
        // reading shifts zeros in: a chain that fails the check is shifted
        // back unchanged (no configupdate), so a later attempt reads it again
        n     <= 8'd0;
        state <= 4'd4;
        if (!m_ok(get_m(chain))) begin
            cfg_err <= 1'b1;
            restore <= 1'b1;
        end else begin
            cfg_err <= 1'b0;
            restore <= 1'b0;
            chain   <= set_m(set_c(set_c(set_c(chain, 0, k_l, 3'sd0), 1, k_l, 3'sd0), 2, k_l, duty_l), m_l);
        end
    end

    // write it back, bit 0 first
    4'd4: begin
        scanclkena <= 1'b1;
        scandata   <= chain[0];
        chain      <= {1'b0, chain[143:1]};
        n          <= n + 1'd1;
        if (n == 8'd144) begin
            scanclkena <= 1'b0;
            if (restore) begin
                cfg_ack <= cfg_s[1];
                state   <= 4'd0;
            end else
                state   <= 4'd5;
        end
    end
    4'd5: begin
        configupdate <= 1'b1;
        state        <= 4'd6;
    end
    4'd6: begin                       // scandone high, then low
        tmo <= tmo + 1'd1;
        if (sdone_s[1] || &tmo) begin
            tmo   <= 8'd0;
            state <= 4'd7;
        end
    end
    // reset: the counters restart in phase. scandone is not waited for here:
    // a level that stays high would hold the request forever
    4'd7: begin
        tmo        <= tmo + 1'd1;
        pll_areset <= tmo < 8'd16;
        if (tmo == 8'd32) begin
            cfg_ack  <= cfg_s[1];
            step_ack <= step_s[2];    // the phase restarts: drop a pending step
            state    <= 4'd0;
        end
    end

    // phase step (Intel handshake): phasestep high for at least 2 clocks and
    // until phasedone has been seen low (it may be low for a single clock, so
    // that is latched), then phasedone back high, then a few quiet clocks
    4'd8: begin
        phasestep <= 1'b1;
        tmo       <= tmo + 1'd1;
        if (!done_s[1]) seen_low <= 1'b1;
        if (((seen_low || !done_s[1]) && tmo >= 8'd1) || tmo == 8'd63) begin
            phasestep <= 1'b0;
            tmo       <= 8'd0;
            state     <= 4'd9;
        end
    end
    4'd9: begin
        tmo <= tmo + 1'd1;
        if ((done_s[1] && tmo >= 8'd2) || tmo == 8'd255) begin
            tmo   <= 8'd0;
            state <= 4'd10;
        end
    end
    4'd10: begin
        tmo <= tmo + 1'd1;
        if (tmo == 8'd7) begin
            step_ack <= step_s[2];
            state    <= 4'd0;
        end
    end
    default: state <= 4'd0;
    endcase
end

endmodule
