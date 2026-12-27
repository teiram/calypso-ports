// The battery RAM (image 0) and the tape (image 1) share the interface of the SD card

module sd_mux(
    input clk,

    input [31:0] lba0,
    input rd0,
    input wr0,
    input [7:0] din0,
    output ack0,

    input [31:0] lba1,
    input rd1,
    input wr1,
    input [7:0] din1,
    output ack1,

    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    output [7:0] sd_din,
    input sd_ack
);

    reg busy;
    reg turn;
    wire ask0 = rd0 | wr0;
    wire ask1 = rd1 | wr1;

    initial {busy, turn} = 2'd0;

    always @(posedge clk) begin
        if (~busy) begin
            if (~sd_ack & (ask0 | ask1)) begin
                busy <= 1'b1;
                turn <= ask1;
            end
        end else if (~sd_ack & ~(turn ? ask1 : ask0)) begin
            busy <= 1'b0;
        end
    end

    assign sd_lba = turn ? lba1 : lba0;
    assign sd_din = turn ? din1 : din0;
    assign sd_rd = {busy & turn & rd1, busy & ~turn & rd0};
    assign sd_wr = {busy & turn & wr1, busy & ~turn & wr0};
    assign ack0 = busy & ~turn & sd_ack;
    assign ack1 = busy & turn & sd_ack;

endmodule
