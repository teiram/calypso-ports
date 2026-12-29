// The picture and the OSD together, as in the top level.

module osd_tb(
    input clk,
    input [1:0] mode,
    input [1:0] border,
    input SPI_SCK,
    input SPI_SS3,
    input SPI_DI,
    output [3:0] left,
    output [3:0] right,
    output [3:0] blue,
    output hs,
    output vs
);

    wire [1:0] pixels;
    wire [1:0] frame;
    wire gray;
    wire hsync;
    wire vsync;
    wire hblank;
    wire vblank;
    wire line_req;
    wire [9:0] line;

    // Vertical stripes of one pixel, inverted in every line
    reg [6:0] a = 7'd0;
    always @(posedge clk) a <= a + 7'd1;

    alto_video alto_video(
        .clk_vid(clk),
        .enable(1'b1),
        .mode(mode),
        .border(border),
        .frame(frame),
        .gray(gray),
        .line_req(line_req),
        .line(line),
        .clk_sys(clk),
        .line_we(1'b1),
        .line_addr(a),
        .line_data(a[6] ? 16'hAAAA : 16'h5555),
        .pixels(pixels),
        .hsync(hsync),
        .vsync(vsync),
        .hblank(hblank),
        .vblank(vblank)
    );

    alto_osd alto_osd(
        .clk_vid(clk), .SPI_SCK(SPI_SCK), .SPI_SS3(SPI_SS3), .SPI_DI(SPI_DI),
        .pixels(pixels), .frame(frame), .gray(gray),
        .hsync(hsync), .vsync(vsync), .hblank(hblank), .vblank(vblank),
        .left(left), .right(right), .blue(blue), .hs(hs), .vs(vs)
    );

endmodule
