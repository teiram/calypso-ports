// The memories: address and output registered, as the altsyncram ones

module rom(input [12:0] address, input clock, output reg [7:0] q);
    reg [7:0] m[0:8191];
    reg [7:0] q1;
    initial $readmemh("rom.hex", m);
    always @(posedge clock) begin
        q1 <= m[address];
        q <= q1;
    end
endmodule

module charrom(input [10:0] address, input clock, output reg [7:0] q);
    reg [7:0] m[0:2047];
    reg [7:0] q1;
    initial $readmemh("charrom.hex", m);
    always @(posedge clock) begin
        q1 <= m[address];
        q <= q1;
    end
endmodule

module ram(input [12:0] address, input clock, input [7:0] data, input wren, output reg [7:0] q);
    reg [7:0] m[0:8191];
    reg [7:0] q1;
    integer i;
    initial for (i = 0; i < 8192; i = i + 1) m[i] = $urandom;
    always @(posedge clock) begin
        q1 <= wren ? data : m[address];
        if (wren) m[address] <= data;
        q <= q1;
    end
endmodule

// The framework's has a slice of no bits that Verilator does not take
module scandoubler_scaledepth #(parameter IN_DEPTH = 6, parameter OUT_DEPTH = 6) (
    input [IN_DEPTH-1:0] d,
    output [OUT_DEPTH-1:0] q
);
    wire [IN_DEPTH+OUT_DEPTH-1:0] w = {d, {OUT_DEPTH{d[0]}}};
    assign q = w[IN_DEPTH+OUT_DEPTH-1 -: OUT_DEPTH];
endmodule
