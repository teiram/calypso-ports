// lint stub for scandoubler_scaledepth.v (verilator-unsupported indexed part select)
module scandoubler_scaledepth #(
  parameter IN_DEPTH = 6,
  parameter OUT_DEPTH = 8,
  parameter MODE = 0
) (
  input  wire [IN_DEPTH-1:0]  d,
  output wire [OUT_DEPTH-1:0] q
);
  assign q = {{(OUT_DEPTH-IN_DEPTH){d[IN_DEPTH-1]}}, d};
endmodule
