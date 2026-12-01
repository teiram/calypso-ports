// lint stub for ../common/mist-modules/user_io.v (SPI/tristate not verilator-lintable; file unchanged)
module user_io #(
  parameter STRLEN = 0,
  parameter SD_IMAGES = 4,
  parameter FEATURES = 0
) (
  input  wire              clk_sys,
  input  wire              clk_sd,
  input  wire [(8*STRLEN)-1:0] conf_str,
  input  wire              SPI_CLK,
  input  wire              SPI_SS_IO,
  output wire              SPI_MISO,
  input  wire              SPI_MOSI,
  output wire [31:0]       status,
  output wire [1:0]        buttons,
  output wire [1:0]        switches,
  output wire              scandoubler_disable,
  output wire              no_csync,
  output wire              ypbpr,
  output reg               key_strobe,
  output reg               key_pressed,
  output wire              key_extended,
  output wire [7:0]        key_code,
  input  wire              sd_conf,
  input  wire              sd_sdhc,
  input  wire [31:0]       sd_lba,
  input  wire [SD_IMAGES-1:0] sd_rd,
  input  wire [SD_IMAGES-1:0] sd_wr,
  output wire              sd_ack,
  output wire [7:0]        sd_dout,
  output wire              sd_dout_strobe,
  input  wire [7:0]        sd_din,
  output wire [8:0]        sd_buff_addr,
  output wire [SD_IMAGES-1:0] img_mounted,
  output wire [63:0]       img_size
);
  initial begin
    key_strobe  = 1'b0;
    key_pressed = 1'b0;
  end
  assign SPI_MISO = 1'b0;
  assign status = 32'h0;
  assign buttons = 2'b00;
  assign switches = 2'b00;
  assign scandoubler_disable = 1'b0;
  assign no_csync = 1'b0;
  assign ypbpr = 1'b0;
  assign key_extended = 1'b0;
  assign key_code = 8'h00;
  assign sd_ack = 1'b0;
  assign sd_dout = 8'h00;
  assign sd_dout_strobe = 1'b0;
  assign sd_buff_addr = 9'h0;
  assign img_mounted = {(SD_IMAGES){1'b0}};
  assign img_size = 64'h0;
endmodule
