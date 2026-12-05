

// freq_meter (from PSRAMTest_MiSTer_ch96, Shaeon) -- measures the frequency of `clk` against a reference clock.
//
// The reference opens a gate for WINDOW reference cycles (1 ms with 50 MHz and
// WINDOW = 50000), `clk` counts its own cycles while the gate is open, and the
// count (kHz when the window is 1 ms) is converted to BCD tenths of MHz:
//   bcd = 4 digits, e.g. 16'h1288 = 128.8 MHz (shown as 128.8 or, with
//   bcd[15:4], as 128).
// A new value every 2 windows. The count crosses clock domains only while it
// is stable (gate closed), so no synchroniser is needed on it.

module freq_meter #(
    parameter integer WINDOW = 50000          // reference cycles per gate (1 ms at 50 MHz)
) (
    input  wire        ref_clk,
    input  wire        clk,
    output reg  [15:0] bcd = 16'h0000
);

    // ------------------------------------------------ reference: gate
    reg [17:0] rc   = 0;
    reg        gate = 1'b0;
    always @(posedge ref_clk) begin
        rc   <= (rc == 2*WINDOW - 1) ? 18'd0 : rc + 1'd1;
        gate <= (rc < WINDOW);
    end

    // ------------------------------------------------ measured clock: count
    reg  [2:0] gs = 3'b000;
    reg [19:0] n  = 0;
    reg [19:0] meas = 0;
    always @(posedge clk) begin
        gs <= {gs[1:0], gate};
        if (gs[2]) n <= n + 1'd1;
        if (gs[2] & ~gs[1]) meas <= n;          // gate closed: latch
        if (~gs[2] & gs[1]) n <= 0;             // gate opened: restart
    end

    // ------------------------------------------------ reference: to BCD
    // at the middle of the closed half: tenths = (meas + 50) / 100, then BCD
    reg [19:0] rem;
    reg [13:0] q;
    reg  [3:0] d3, d2, d1;
    reg  [2:0] st = 0;
    always @(posedge ref_clk) begin
        case (st)
            0: if (rc == WINDOW + WINDOW/2) begin
                    rem <= meas + 20'd50; q <= 0; st <= 1;
                end
            1: if (rem >= 100) begin rem <= rem - 20'd100; q <= q + 1'd1; end
               else begin rem <= q; d3 <= 0; d2 <= 0; d1 <= 0; st <= 2; end
            2: if (rem >= 1000) begin rem <= rem - 20'd1000; d3 <= d3 + 1'd1; end else st <= 3;
            3: if (rem >= 100)  begin rem <= rem - 20'd100;  d2 <= d2 + 1'd1; end else st <= 4;
            4: if (rem >= 10)   begin rem <= rem - 20'd10;   d1 <= d1 + 1'd1; end else st <= 5;
            5: begin
                    bcd <= (q > 14'd9999) ? 16'h9999 : {d3, d2, d1, rem[3:0]};
                    st  <= 0;
                end
            default: st <= 0;
        endcase
    end

endmodule
