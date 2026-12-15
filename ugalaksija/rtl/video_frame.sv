// Blanking around the picture and syncs for monitors. Those of the computer last 12 pixels and
// 43 lines.

module video_frame(
    input clk,
    input hsync_n,
    input vsync_n,

    output reg hblank,
    output reg vblank,
    output reg hsync_out_n,
    output reg vsync_out_n
);

    // Eight clocks per pixel, 384 x 320 in total. The line starts 25 pixels before the sync of
    // the computer, to centre the picture in a monitor: the 256 x 208 text starts at 92, 64
    localparam H_TOTAL = 9'd384;
    localparam H_SHIFT = 9'd25;
    localparam H_SYNC = 9'd24;
    localparam H_START = 9'd60;
    localparam H_END = 9'd380;
    localparam V_START = 9'd48;
    localparam V_END = 9'd288;
    localparam V_SYNC = 9'd4;

    reg [2:0] phase;
    reg [8:0] x;
    reg [8:0] y;
    reg old_hsync_n;
    reg old_vsync_n;
    reg new_frame;

    always @(posedge clk) begin
        old_hsync_n <= hsync_n;
        old_vsync_n <= vsync_n;
        if (old_vsync_n & ~vsync_n)
            new_frame <= 1'b1;

        phase <= phase + 3'd1;
        if (phase == 3'd7) begin
            x <= x + 9'd1;
            if (x == H_TOTAL - 9'd1) begin
                x <= 9'd0;
                y <= new_frame ? 9'd0 : y + 9'd1;
                new_frame <= 1'b0;
            end
        end
        if (old_hsync_n & ~hsync_n) begin
            phase <= 3'd0;
            x <= H_SHIFT;
        end

        hblank <= x < H_START || x >= H_END;
        vblank <= y < V_START || y >= V_END;
        hsync_out_n <= x >= H_SYNC;
        vsync_out_n <= y >= V_SYNC;
    end

endmodule
