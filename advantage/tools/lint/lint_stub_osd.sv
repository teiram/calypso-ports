// lint stub for ../common/mist-modules/osd.v (reg initializer + nonblocking mix not verilator-lintable; file unchanged)
module osd #(
  parameter OSD_X_OFFSET = 0,
  parameter OSD_Y_OFFSET = 0,
  parameter OSD_COLOR = 0,
  parameter OSD_AUTO_CE = 1,
  parameter USE_BLANKS = 0,
  parameter OUT_COLOR_DEPTH = 6,
  parameter BIG_OSD = 0
) (
  input  wire                    clk_sys,
  input  wire                    ce,
  input  wire                    SPI_SCK,
  input  wire                    SPI_SS3,
  input  wire                    SPI_DI,
  input  wire [1:0]              rotate,
  input  wire [OUT_COLOR_DEPTH-1:0] R_in,
  input  wire [OUT_COLOR_DEPTH-1:0] G_in,
  input  wire [OUT_COLOR_DEPTH-1:0] B_in,
  input  wire                    HBlank,
  input  wire                    VBlank,
  input  wire                    HSync,
  input  wire                    VSync,
  output wire [OUT_COLOR_DEPTH-1:0] R_out,
  output wire [OUT_COLOR_DEPTH-1:0] G_out,
  output wire [OUT_COLOR_DEPTH-1:0] B_out,
  output wire                    osd_enable
);
  assign {R_out, G_out, B_out} = {(OUT_COLOR_DEPTH){1'b0}};
  assign osd_enable = 1'b0;
endmodule
