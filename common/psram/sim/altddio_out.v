`timescale 1ps/1ps
// simulation stand-in for the altera_mf ALTDDIO_OUT (width 1)
module altddio_out #(parameter width = 1) (
    input  [width-1:0] datain_h,
    input  [width-1:0] datain_l,
    input              outclock,
    output [width-1:0] dataout,
    input aclr, input aset, input oe, output oe_out, input outclocken,
    input sclr, input sset
);
reg [width-1:0] h, l;
always @(posedge outclock) h <= datain_h;
always @(negedge outclock) l <= datain_l;
assign dataout = outclock ? h : l;
endmodule
