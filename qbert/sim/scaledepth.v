// Stand-in for scandoubler_scaledepth, which verilator doesn't take: repeats the bits
module scandoubler_scaledepth #(parameter IN_DEPTH = 6, parameter OUT_DEPTH = 6)(
    input [IN_DEPTH-1:0] d, output [OUT_DEPTH-1:0] q);
wire [IN_DEPTH*8-1:0] rep = {8{d}};
assign q = rep[IN_DEPTH*8-1 -: OUT_DEPTH];
endmodule
