// The speaker does not follow pulses of 20 kHz: three low-pass stages, 3.8 kHz together at 48 MHz
module speaker (
    input  logic        clk,
    input  logic        in,
    output logic [15:0] out
);

logic [25:0] s1 = '0;
logic [25:0] s2 = '0;
logic [25:0] s3 = '0;

always_ff @(posedge clk) begin
    s1 <= s1 - {10'd0, s1[25:10]} + {10'd0, {1'b0, {15{in}}}};
    s2 <= s2 - {10'd0, s2[25:10]} + {10'd0, s1[25:10]};
    s3 <= s3 - {10'd0, s3[25:10]} + {10'd0, s2[25:10]};
end

assign out = s3[25:10];

endmodule
