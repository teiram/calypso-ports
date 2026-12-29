// The OSD over the picture. Red and green of mist_video carry the two pixels
// of each clock, and its blue the color of the OSD. The border is added later:
// mist_video doesn't let through what is out of the line that the OSD gets.

module alto_osd #(
    parameter BIG_OSD = 1'b1
) (
    input clk_vid,

    input SPI_SCK,
    input SPI_SS3,
    input SPI_DI,

    input [1:0] pixels,
    input [1:0] frame,
    input gray,
    input hsync,
    input vsync,
    input hblank,
    input vblank,

    output [3:0] left,
    output [3:0] right,
    output [3:0] blue,
    output hs,
    output vs
);

    // Clocks from the input to the output of mist_video
    localparam DELAY = 5;

    wire [3:0] osd_left;
    wire [3:0] osd_right;
    wire [3:0] osd_blue;

    mist_video #(
        .COLOR_DEPTH(4),
        .USE_BLANKS(1'b1),
        .OSD_COLOR(3'b001),
        .OUT_COLOR_DEPTH(4),
        .BIG_OSD(BIG_OSD))
    mist_video(
        .clk_sys(clk_vid),
        .SPI_SCK(SPI_SCK),
        .SPI_SS3(SPI_SS3),
        .SPI_DI(SPI_DI),
        .R({4{pixels[1]}}),
        .G({4{pixels[0]}}),
        .B(4'd0),
        .HBlank(hblank),
        .VBlank(vblank),
        .HSync(hsync),
        .VSync(vsync),
        .VGA_R(osd_left),
        .VGA_G(osd_right),
        .VGA_B(osd_blue),
        .VGA_VS(vs),
        .VGA_HS(hs),
        .VGA_HB(),
        .VGA_VB(),
        .VGA_DE(),
        .osd_enable(),
        .ce_divider(3'd0),
        .rotate(2'b00),
        .blend(1'b0),
        .scandoubler_disable(1'b1),
        .no_csync(1'b1),
        .scanlines(2'b00),
        .ypbpr(1'b0)
    );

    reg [2:0] border[DELAY];
    integer i;
    always @(posedge clk_vid) begin
        border[0] <= {gray, frame};
        for (i = 1; i < DELAY; i = i + 1) border[i] <= border[i - 1];
    end

    wire [3:0] level = {1'b0, border[DELAY - 1][2], 2'b00};
    assign left = osd_left | {4{border[DELAY - 1][1]}} | level;
    assign right = osd_right | {4{border[DELAY - 1][0]}} | level;
    assign blue = osd_blue;

endmodule
