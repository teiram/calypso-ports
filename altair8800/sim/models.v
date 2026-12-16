// The memories made with the wizard: address and output registered

module font_rom(input clock, input [10:0] address, output reg [9:0] q);
    reg [9:0] m[0:2047];
    reg [9:0] q1;
    initial $readmemh("font.hex", m);
    always @(posedge clock) begin
        q1 <= m[address];
        q <= q1;
    end
endmodule

module click_sound_rom(input clock, input [11:0] address, output reg [15:0] q);
    always @(posedge clock) q <= 16'd0;
endmodule

module videoram(
    input clock,
    input [11:0] address_a,
    input wren_a,
    input [8:0] data_a,
    output reg [8:0] q_a,
    input wren_b,
    input [8:0] data_b,
    input [11:0] address_b,
    output reg [8:0] q_b
);
    reg [8:0] m[0:4095];
    reg [8:0] a1;
    reg [8:0] b1;
    always @(posedge clock) begin
        if (wren_a)
            m[address_a] <= data_a;
        a1 <= m[address_a];
        b1 <= m[address_b];
        q_a <= a1;
        q_b <= b1;
    end
endmodule
