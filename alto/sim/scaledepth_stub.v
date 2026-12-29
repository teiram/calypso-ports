// The scandoubler_scaledepth of mist-modules for equal depths: Verilator does
// not accept the branch for the other ones.

module scandoubler_scaledepth #(
    parameter IN_DEPTH = 6,
    parameter OUT_DEPTH = 6
) (
    input [IN_DEPTH-1:0] d,
    output [OUT_DEPTH-1:0] q
);

    assign q = d;

endmodule
