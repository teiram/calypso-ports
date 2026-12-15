module ps2mouse
(
	input            clk,	// 20MHz
	input            reset,

	input            strobe,
	output [5:0] data,

	input     [24:0] ps2_mouse
);
assign data=0;
endmodule
