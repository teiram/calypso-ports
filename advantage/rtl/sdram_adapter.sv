// Toggle-handshake byte port in front of Sorgelig's sdram controller (8-bit mode).
//   req_t != ack_t: new request, we/addr/din held until ack
//   ack_t <= req_t: done, dout valid for reads
// ready = power-up sequence finished (not the per-access ready of sdram.sv).

module sdram_adapter #(
    parameter CLK_HZ = 48_000_000
) (
    input clk,
    input init,

    input req_t,
    output reg ack_t,
    input we,
    input [22:0] addr,
    input [7:0] din,
    output reg [7:0] dout,
    output ready,

    inout [15:0] SDRAM_DQ,
    output [12:0] SDRAM_A,
    output SDRAM_DQML,
    output SDRAM_DQMH,
    output [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_CKE
);

    localparam IDLE = 2'd0;
    localparam ISSUE = 2'd1;
    localparam WAIT = 2'd2;

    wire [15:0] s_dout;
    wire s_ready;
    reg s_we;
    reg s_rd;
    reg [22:0] s_addr;
    reg [7:0] s_din;

    sdram #(
        .CLK_HZ(CLK_HZ))
    sd(
        .init(init),
        .clk(clk),

        .SDRAM_DQ(SDRAM_DQ),
        .SDRAM_A(SDRAM_A),
        .SDRAM_DQML(SDRAM_DQML),
        .SDRAM_DQMH(SDRAM_DQMH),
        .SDRAM_BA(SDRAM_BA),
        .SDRAM_nCS(SDRAM_nCS),
        .SDRAM_nWE(SDRAM_nWE),
        .SDRAM_nRAS(SDRAM_nRAS),
        .SDRAM_nCAS(SDRAM_nCAS),
        .SDRAM_CKE(SDRAM_CKE),

        .wtbt(2'b00),
        .addr(s_addr),
        .dout(s_dout),
        .din({8'h00, s_din}),
        .we(s_we),
        .rd(s_rd),
        .ready(s_ready)
    );

    reg [1:0] st;
    reg [1:0] cnt;
    reg req_l;
    reg inited = 1'b0;

    always @(posedge clk) begin
        if (init) inited <= 1'b0;
        else if (s_ready) inited <= 1'b1;
    end

    assign ready = inited;

    always @(posedge clk) begin
        if (init) begin
            st <= IDLE;
            ack_t <= req_t;
            s_we <= 1'b0;
            s_rd <= 1'b0;
            cnt <= 2'd0;
        end else begin
            case (st)
                IDLE: begin
                    if (req_t != ack_t && s_ready) begin
                        s_addr <= addr;
                        s_din <= din;
                        req_l <= req_t;
                        s_we <= we;
                        s_rd <= ~we;
                        cnt <= 2'd0;
                        st <= ISSUE;
                    end
                end

                // keep rd/we high long enough for the sdram edge detector
                ISSUE: begin
                    cnt <= cnt + 2'd1;
                    if (cnt == 2'd2) begin
                        s_we <= 1'b0;
                        s_rd <= 1'b0;
                        st <= WAIT;
                    end
                end

                WAIT: begin
                    if (s_ready) begin
                        dout <= s_dout[7:0];
                        ack_t <= req_l;
                        st <= IDLE;
                    end
                end

                default: st <= IDLE;
            endcase
        end
    end

endmodule
