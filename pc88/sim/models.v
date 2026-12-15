module KBTBLN(input [7:0] address, input clock, output reg [7:0] q); reg [7:0] m[0:255]; initial $readmemh("kbtbln.mem", m); always @(posedge clock) q <= m[address]; endmodule
module KBTBLE0(input [7:0] address, input clock, output reg [7:0] q); reg [7:0] m[0:255]; initial $readmemh("kbtble0.mem", m); always @(posedge clock) q <= m[address]; endmodule
module fontram(input clock, input [7:0] data, input [11:0] rdaddress, input [11:0] wraddress, input wren, output reg [7:0] q);
 reg [7:0] m[0:4095]; always @(posedge clock) begin if (wren) m[wraddress] <= data; q <= m[rdaddress]; end endmodule
module sectram(input [8:0] address_a, input [8:0] address_b, input clock, input [7:0] data_a, input [7:0] data_b, input wren_a, input wren_b, output reg [7:0] q_a, output reg [7:0] q_b);
 reg [7:0] m[0:511]; always @(posedge clock) begin q_a <= wren_a ? data_a : m[address_a]; q_b <= wren_b ? data_b : m[address_b]; if (wren_a) m[address_a] <= data_a; if (wren_b) m[address_b] <= data_b; end endmodule
module fecbuf(input [7:0] address_a, input [7:0] address_b, input clock_a, input clock_b, input [15:0] data_a, input [15:0] data_b, input wren_a, input wren_b, output reg [15:0] q_a, output reg [15:0] q_b);
 reg [15:0] m[0:255]; always @(posedge clock_a) begin q_a <= wren_a ? data_a : m[address_a]; q_b <= wren_b ? data_b : m[address_b]; if (wren_a) m[address_a] <= data_a; if (wren_b) m[address_b] <= data_b; end endmodule
module sramram(input [12:0] address_a, input [13:0] address_b, input [1:0] byteena_a, input clock, input [15:0] data_a, input [7:0] data_b, input wren_a, input wren_b, output [15:0] q_a, output [7:0] q_b); assign q_a=0; assign q_b=0; endmodule
// GHDL flattens this table into one 8192-bit vector, far too slow to simulate
module tracktable(input [9:0] wraddr, input [7:0] wrdat, input wr, input [7:0] \table , input clk, output reg [31:0] haddr);
 reg [31:0] m[0:255]; reg [31:0] imgsize; reg [7:0] b0,b1,b2; integer i; initial for (i=0;i<256;i=i+1) m[i]=0;
 wire [7:0] wa=wraddr[9:2]; wire [31:0] w={wraddr[1:0]==2'd3 ? wrdat : 8'h00,b2,b1,b0};
 always @(posedge clk) begin
  haddr <= m[\table ];
  if (wr) begin
   case (wraddr[1:0]) 2'd0: b0 <= wrdat; 2'd1: b1 <= wrdat; 2'd2: b2 <= wrdat; default: ; endcase
   if (wa==8'd7) imgsize <= w;
   m[wa] <= (wa>8'd7 && w>=imgsize) ? 32'd0 : w;
  end
 end
endmodule
