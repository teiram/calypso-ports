// lint stub for ../common/mist-modules/i2s.v (reg initializer + nonblocking mix not verilator-lintable; file unchanged)
module i2s #(
  parameter SCLK_RATE = 0
) (
  input  wire        reset,
  input  wire        clk,
  input  wire [31:0] clk_rate,
  output reg         sclk,
  output reg         lrclk,
  output reg         sdata,
  input  wire [15:0] left_chan,
  input  wire [15:0] right_chan
);
  initial begin
    sclk = 1'b0;
    lrclk = 1'b0;
    sdata = 1'b0;
  end
endmodule
