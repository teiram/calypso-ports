`default_nettype wire
// clock_divider.v
// Clock-ENABLE generator for the single-clock Lisa core.
//
// The whole core runs on one real clock, clk_sys (81.50016 MHz, straight off the
// PLL and on a global clock network). Every "clock" the Lisa needs is provided
// here as a one-clk_sys-cycle enable strobe that pulses at the moment the old
// derived clock had a rising edge. Consumers use `@(posedge clk_sys) if (x_en)`
// instead of `@(posedge x)`, which removes all the fabric-routed derived clocks
// that could not meet hold timing / route.
//
// Exact (harmonic) rates use counters; the non-harmonic rates use a phase
// accumulator whose CARRY-OUT is the strobe (average frequency correct to a few
// ppm, one-cycle-wide pulse, glitch-free).
//
//   dotck_en    selectable: /4 (20.4MHz), /2 (40.75), 3-of-4 (~61.1), /1 (81.5)
//   c16m_en     clk_sys / 5   -> 16.300032 MHz
//   c5m_en      clk_sys / 16  ->  5.09376  MHz
//   copck2x_en  ~7.80    MHz  (COPCK_2x)   phase accumulator
//   sccck2x_en  ~7.3728  MHz  (SCCCK_2x)   phase accumulator
//   usbclk_en   ~12.00   MHz  (usbclk)     phase accumulator
//
// See todo.md: the ~61.1MHz (60M turbo) DOTCK enable is an irregular 3-of-4
// pattern; the 20/40/80 modes are exact.

`timescale 1 ps / 1 ps

module clock_divider (
    input  wire        clk_sys,     // 81.50016 MHz master clock
    input  wire [1:0]  speed_sel,   // DOTCK speed select (async; synchronized here)
    output wire        dotck_en,    // DOTCK rising-edge strobe (rate per speed_sel)
    output wire        c16m_en,     // 16.300032 MHz strobe
    output wire        c5m_en,      //  5.09376  MHz strobe
    output wire        copck2x_en,  //  7.80     MHz strobe
    output wire        sccck2x_en,  //  7.3728   MHz strobe
    output wire        usbclk_en    // 12.00     MHz strobe
);

    // --- Synchronize the (async) speed-select switches into clk_sys ---------
    (* ASYNC_REG = "TRUE" *) reg [1:0] speed_sel_meta = 2'b11;
    (* ASYNC_REG = "TRUE" *) reg [1:0] speed_sel_sync = 2'b11;
    always @(posedge clk_sys) begin
        speed_sel_meta <= speed_sel;
        speed_sel_sync <= speed_sel_meta;
    end

    // Calypso: clk_sys is 40.75008 MHz (half the MiSTer clock), 1x speed only.

    // --- DOTCK enable = clk_sys / 2 -> 20.37504 MHz --------------------------
    reg dcnt = 1'b0;
    always @(posedge clk_sys) begin
        dcnt <= ~dcnt;
    end
    assign dotck_en = dcnt;

    // --- C16M enable = 2 of every 5 clk_sys -> 16.300032 MHz ----------------
    reg [2:0] c16m_cnt = 3'd0;
    always @(posedge clk_sys) begin
        if (c16m_cnt == 3'd4)
            c16m_cnt <= 3'd0;
        else
            c16m_cnt <= c16m_cnt + 3'd1;
    end
    assign c16m_en = (c16m_cnt == 3'd0) || (c16m_cnt == 3'd2);

    // --- C5M enable = clk_sys / 8 -> 5.09376 MHz -----------------------------
    reg [2:0] c5m_cnt = 3'd0;
    always @(posedge clk_sys) begin
        c5m_cnt <= c5m_cnt + 3'd1;
    end
    assign c5m_en = (c5m_cnt == 3'd0);

    // --- COPCK_2x enable ~7.80 MHz: inc = round((7.80 / 40.75008) * 2^32) ----
    reg [31:0] copck_acc = 32'd0;
    wire [32:0] copck_sum = {1'b0, copck_acc} + 33'd822102556;
    always @(posedge clk_sys) begin
        copck_acc <= copck_sum[31:0];
    end
    assign copck2x_en = copck_sum[32];

    // --- SCCCK_2x enable ~7.3728 MHz: inc = round((7.3728 / 40.75008) * 2^32)
    reg [31:0] sccck_acc = 32'd0;
    wire [32:0] sccck_sum = {1'b0, sccck_acc} + 33'd777076631;
    always @(posedge clk_sys) begin
        sccck_acc <= sccck_sum[31:0];
    end
    assign sccck2x_en = sccck_sum[32];

    // --- usbclk enable ~12.00 MHz: inc = round((12.00 / 40.75008) * 2^32) ---
    reg [31:0] usb_acc = 32'd0;
    wire [32:0] usb_sum = {1'b0, usb_acc} + 33'd1264773162;
    always @(posedge clk_sys) begin
        usb_acc <= usb_sum[31:0];
    end
    assign usbclk_en = usb_sum[32];

endmodule
