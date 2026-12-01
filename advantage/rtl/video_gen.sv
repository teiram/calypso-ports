// Northstar Advantage video: 640 x 240 monochrome bitmap, 80 bytes per line,
// 256 display RAM rows that wrap. Start Scan (port 90h) selects the top row.
// RAM byte address = {column, row}, bit 7 is the leftmost pixel.
// Raster: 800 x 262 at 12.6 MHz dots (15.75 kHz / 60 Hz), so that after the
// scandoubler it is standard 640x480 VGA timing (16/96/48 porches) and monitors
// show all 640 pixels. The original HTIM/VTIM PROMs are not known.

module video_gen #(
    parameter PIX_DIV = 2               // dot clock = clk / PIX_DIV (25.2 MHz / 2)
) (
    input clk,
    input reset,

    input [7:0] start_scan,
    input blank,

    output [14:0] vaddr,
    input [7:0] vdata,                  // registered, 1 clk after vaddr

    output pix,
    output hsync,
    output vsync,
    output hblank,
    output vblank,
    output reg vscan_end,               // 1-clk pulse at the start of vertical blank
    output ce_pix
);

    localparam H_ACT = 640;
    localparam HS_BEG = H_ACT + 16;
    localparam HS_END = HS_BEG + 96;
    localparam H_TOTAL = HS_END + 48;
    localparam V_ACT = 240;
    localparam VS_BEG = V_ACT + 5;      // 10 / 2 / 33 lines after doubling
    localparam VS_END = VS_BEG + 1;
    localparam V_TOTAL = 262;

    reg [3:0] div = 4'd0;

    always @(posedge clk) begin
        div <= (reset || div == PIX_DIV-1) ? 4'd0 : div + 4'd1;
    end

    assign ce_pix = (div == PIX_DIV-1);

    reg [9:0] hc = 10'd0;
    reg [8:0] vc = 9'd0;
    reg [7:0] shift = 8'd0;

    wire last_px = (hc == H_TOTAL-1);
    wire [8:0] vc_n = last_px ? ((vc == V_TOTAL-1) ? 9'd0 : vc + 9'd1) : vc;
    wire [9:0] hc_n = last_px ? 10'd0 : hc + 10'd1;
    wire [7:0] row = start_scan + vc_n[7:0];

    // byte loaded at the end of the current character cell
    assign vaddr = {hc_n[9:3], row};

    always @(posedge clk) begin
        vscan_end <= 1'b0;
        if (reset) begin
            hc <= 10'd0;
            vc <= 9'd0;
            shift <= 8'd0;
        end else if (ce_pix) begin
            if (hc[2:0] == 3'd7) shift <= vdata;
            else shift <= {shift[6:0], 1'b0};
            hc <= hc_n;
            if (last_px) begin
                vc <= vc_n;
                if (vc == V_ACT-1) vscan_end <= 1'b1;
            end
        end
    end

    assign hblank = (hc >= H_ACT);
    assign vblank = (vc >= V_ACT);
    assign hsync = (hc >= HS_BEG && hc < HS_END);
    assign vsync = (vc >= VS_BEG && vc < VS_END);
    assign pix = shift[7] & ~hblank & ~vblank & ~blank;

endmodule
