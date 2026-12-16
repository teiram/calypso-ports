// 8255 in mode 0

module ppi(
    input clk,
    input reset,

    input cs,
    input wr,
    input [1:0] addr,
    input [7:0] din,
    output [7:0] dout,

    input [7:0] pa_in,
    output reg [7:0] pa,
    input [7:0] pb_in,
    output reg [7:0] pb,
    output [7:0] pc // the bits set as inputs are high
);

    reg a_in;
    reg b_in;
    reg ch_in;
    reg cl_in;
    reg [7:0] c;

    assign pc = c | {{4{ch_in}}, {4{cl_in}}};
    assign dout = addr == 2'd0 ? (a_in ? pa_in : pa) :
                  addr == 2'd1 ? (b_in ? pb_in : pb) :
                  addr == 2'd2 ? pc : 8'hff;

    always @(posedge clk) begin
        if (reset) begin
            {a_in, b_in, ch_in, cl_in} <= 4'b1111;
            {pa, pb, c} <= 24'd0;
        end else if (cs & wr) begin
            case (addr)
                2'd0: pa <= din;
                2'd1: pb <= din;
                2'd2: c <= din;
                default:
                    if (din[7]) begin
                        {a_in, ch_in, b_in, cl_in} <= {din[4:3], din[1:0]};
                        {pa, pb, c} <= 24'd0;
                    end else begin
                        c[din[3:1]] <= din[0];
                    end
            endcase
        end
    end

endmodule
