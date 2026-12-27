// The four images share the interface of the SD card: 0 battery RAM, 1 tape, 2 and 3 the drives of
// the TF-20. The tape goes first, as it can not wait.

module sd_mux(
    input clk,

    input [31:0] lba [0:3],
    input [3:0] rd,
    input [3:0] wr,
    input [7:0] din [0:3],
    output [3:0] ack,

    output [31:0] sd_lba,
    output [3:0] sd_rd,
    output [3:0] sd_wr,
    output [7:0] sd_din,
    input sd_ack
);

    reg busy;
    reg [1:0] turn;
    wire [3:0] ask = rd | wr;
    wire [3:0] grant = busy ? 4'd1 << turn : 4'd0;

    initial begin
        busy = 1'b0;
        turn = 2'd0;
    end

    always @(posedge clk) begin
        if (~busy) begin
            if (~sd_ack & |ask) begin
                busy <= 1'b1;
                turn <= ask[1] ? 2'd1 : ask[2] ? 2'd2 : ask[3] ? 2'd3 : 2'd0;
            end
        end else if (~sd_ack & ~ask[turn]) begin
            busy <= 1'b0;
        end
    end

    assign sd_lba = lba[turn];
    assign sd_din = din[turn];
    assign sd_rd = rd & grant;
    assign sd_wr = wr & grant;
    assign ack = sd_ack ? grant : 4'd0;

endmodule
