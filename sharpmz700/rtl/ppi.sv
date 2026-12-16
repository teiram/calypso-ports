// 8255 in mode 0

module ppi(
    input clk,
    input reset,

    input cs,
    input wr,
    input [1:0] addr,
    input [7:0] din,
    output [7:0] dout,

    output [7:0] pa, // high when it is an input
    input [7:0] pb_in,
    input [7:0] pc_in,
    output [7:0] pc
);

    reg a_in;
    reg ch_in;
    reg cl_in;
    reg [7:0] a;
    reg [7:0] c;

    assign pa = a | {8{a_in}};
    assign pc = {ch_in ? 4'hf : c[7:4], cl_in ? 4'hf : c[3:0]};
    assign dout = addr == 2'd0 ? pa :
                  addr == 2'd1 ? pb_in :
                  addr == 2'd2 ? {ch_in ? pc_in[7:4] : c[7:4], cl_in ? pc_in[3:0] : c[3:0]} : 8'hff;

    always @(posedge clk) begin
        if (reset) begin
            {a_in, ch_in, cl_in} <= 3'b111;
            {a, c} <= 16'd0;
        end else if (cs & wr) begin
            case (addr)
                2'd0: a <= din;
                2'd1: ;
                2'd2: c <= din;
                default:
                    if (din[7]) begin
                        {a_in, ch_in, cl_in} <= {din[4:3], din[0]};
                        {a, c} <= 16'd0;
                    end else begin
                        c[din[3:1]] <= din[0];
                    end
            endcase
        end
    end

endmodule
