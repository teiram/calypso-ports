// Clean raster from the Lisa's video outputs (after Apple-Lisa.sv in the MiSTer core).
// The active pixels straddle the raw _HSYNC, so each line is captured into a line buffer
// from an origin placed in the blanking gap and read back one line later inside a fixed
// 720-dot window, with the horizontal sync after it in the blanking. Vertically, 363 lines
// are counted from the line after VA_overflow falls.

module lisa_video (
    input clk,
    input ce,

    input hsync_n,
    input va_overflow,
    input vid,

    output reg pixel,
    output reg hsync,
    output reg vsync,
    output reg hblank,
    output reg vblank
);

    localparam [10:0] ORIGIN_DELAY = 11'd144;
    localparam [10:0] X0_READ = 11'd70;
    localparam [10:0] H_ACTIVE = 11'd720;
    localparam [10:0] DE_START = 11'd20;
    // HSync in the blanking: 16 dots after the active window, 64 wide (lines are ~895 dots)
    localparam [10:0] HS_START = DE_START + H_ACTIVE + 11'd16;
    localparam [10:0] HS_WIDTH = 11'd64;
    localparam [9:0] V_ACTIVE = 10'd363;

    reg old_hsync_n = 1'b1;
    reg va_line = 1'b1;
    reg va_fell = 1'b0;
    reg [9:0] vcnt = 10'd511;
    reg [10:0] since_hs = 11'd2047;
    reg [10:0] hcnt = 11'd0;
    reg wr_sel = 1'b0;

    wire hs_rise = ~old_hsync_n & hsync_n;

    always @(posedge clk) begin
        if (ce) begin
            old_hsync_n <= hsync_n;
            if (hs_rise) begin
                since_hs <= 11'd0;
                if (!va_overflow && va_line) begin
                    va_fell <= 1'b1;
                end else if (va_fell) begin
                    va_fell <= 1'b0;
                    vcnt <= 10'd0;
                end else if (vcnt < 10'd511) begin
                    vcnt <= vcnt + 10'd1;
                end
                va_line <= va_overflow;
            end else if (since_hs != 11'd2047) begin
                since_hs <= since_hs + 11'd1;
            end

            if (since_hs == ORIGIN_DELAY) begin
                hcnt <= 11'd0;
                wr_sel <= ~wr_sel;
            end else begin
                hcnt <= hcnt + 11'd1;
            end
        end
    end

    // Ping-pong line buffer, 2 x 1024 x 1
    reg lbuf[0:2047];

    wire [10:0] rd_addr = X0_READ + (hcnt - DE_START);
    wire in_de = (hcnt >= DE_START) && (hcnt < DE_START + H_ACTIVE);

    always @(posedge clk) begin
        if (ce) begin
            lbuf[{wr_sel, hcnt[9:0]}] <= vid;
            pixel <= lbuf[{~wr_sel, rd_addr[9:0]}];
            hblank <= ~in_de;
            vblank <= vcnt >= V_ACTIVE;
            hsync <= (hcnt >= HS_START) && (hcnt < HS_START + HS_WIDTH);
        end
    end

    // VSync: 3 lines from the first line boundary after VA_overflow rises
    reg old_va = 1'b0;
    reg va_armed = 1'b0;
    reg [1:0] vs_cnt = 2'd0;

    always @(posedge clk) begin
        if (ce) begin
            old_va <= va_overflow;
            if (va_overflow && !old_va)
                va_armed <= 1'b1;
            if (hs_rise) begin
                if (va_armed) begin
                    vsync <= 1'b1;
                    vs_cnt <= 2'd0;
                    va_armed <= 1'b0;
                end else if (vsync) begin
                    if (vs_cnt == 2'd2)
                        vsync <= 1'b0;
                    else
                        vs_cnt <= vs_cnt + 2'd1;
                end
            end
        end
    end

endmodule
