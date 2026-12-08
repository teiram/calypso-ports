// Raster for the 24x80 text screen: 8x12 cells, 640x288 active.
// 800x312 at 12.6 MHz dots: 15.75 kHz / 50.5 Hz, 31.5 kHz after the scandoubler.
// Horizontal timing as VGA (640 active, 16 / 96 / 48), so monitors show all 80 columns.
// Vertical: 288 active, 1 / 3 / 20; a longer back porch keeps the top row inside the screen.

module video_timing(
    input clk,
    input ce_pix,

    output reg [9:0] hc,
    output reg [8:0] vc,
    output reg hblank,
    output reg vblank,
    output reg hsync,
    output reg vsync
);

localparam H_ACTIVE = 640;
localparam H_FP = 16;
localparam H_SYNC = 96;
localparam H_TOTAL = 800;

localparam V_ACTIVE = 288;
localparam V_FP = 1;
localparam V_SYNC = 3;
localparam V_TOTAL = 312;

always @(posedge clk) begin
    if (ce_pix) begin
        if (hc == H_TOTAL - 1) begin
            hc <= 0;
            vc <= (vc == V_TOTAL - 1) ? 9'd0 : vc + 1'd1;
        end
        else
            hc <= hc + 1'd1;

        hblank <= (hc >= H_ACTIVE - 1) && (hc != H_TOTAL - 1);
        hsync <= (hc >= H_ACTIVE + H_FP - 1) && (hc < H_ACTIVE + H_FP + H_SYNC - 1);
        if (hc == H_TOTAL - 1) begin
            vblank <= (vc >= V_ACTIVE - 1) && (vc != V_TOTAL - 1);
            vsync <= (vc >= V_ACTIVE + V_FP - 1) && (vc < V_ACTIVE + V_FP + V_SYNC - 1);
        end
    end
end

endmodule
