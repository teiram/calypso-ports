// lint stub for ../common/mist-modules/data_io.v (tristate not verilator-lintable; file unchanged)
module data_io #(
  parameter STRLEN = 0
) (
  input  wire        clk_sys,
  input  wire        SPI_SCK,
  input  wire        SPI_SS2,
  input  wire        SPI_SS4,
  input  wire        SPI_DI,
  inout  wire        SPI_DO,
  output wire        ioctl_download,
  output wire [7:0]  ioctl_index,
  output wire        ioctl_wr,
  output wire [24:0] ioctl_addr,
  output wire [7:0]  ioctl_dout,
  input  wire        ioctl_wait
);
  assign ioctl_download = 1'b0;
  assign ioctl_index = 8'h00;
  assign ioctl_wr = 1'b0;
  assign ioctl_addr = 25'h0;
  assign ioctl_dout = 8'h00;
endmodule
