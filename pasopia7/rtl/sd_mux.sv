// The floppy drives (images 0 and 1), the tape (2) and the RAM PAC (3) share the interface of the SD card

module sd_mux(
    input clk,

    input [31:0] fd_lba,
    input [1:0] fd_rd,
    input [1:0] fd_wr,
    input [7:0] fd_din,
    output fd_ack,

    input [31:0] tape_lba,
    input tape_rd,
    output tape_ack,

    input [31:0] pac_lba,
    input pac_rd,
    input pac_wr,
    input [7:0] pac_din,
    output pac_ack,

    output [31:0] sd_lba,
    output [3:0] sd_rd,
    output [3:0] sd_wr,
    output [7:0] sd_din,
    input sd_ack
);

    reg busy;
    reg [2:0] owner; // RAM PAC, tape, floppy
    wire [2:0] ask = {pac_rd | pac_wr, tape_rd, |fd_rd | |fd_wr};

    initial {busy, owner} = 4'd0;

    // the tape can not wait
    always @(posedge clk) begin
        if (~busy) begin
            if (~sd_ack & |ask) begin
                busy <= 1'b1;
                owner <= ask[1] ? 3'b010 : ask[0] ? 3'b001 : 3'b100;
            end
        end else if (~sd_ack & ~|(ask & owner)) begin
            busy <= 1'b0;
        end
    end

    assign sd_lba = owner[1] ? tape_lba : owner[2] ? pac_lba : fd_lba;
    assign sd_din = owner[2] ? pac_din : fd_din;
    assign sd_rd = ~busy ? 4'd0 : {pac_rd & owner[2], tape_rd & owner[1], fd_rd & {2{owner[0]}}};
    assign sd_wr = ~busy ? 4'd0 : {pac_wr & owner[2], 1'b0, fd_wr & {2{owner[0]}}};
    assign fd_ack = busy & owner[0] & sd_ack;
    assign tape_ack = busy & owner[1] & sd_ack;
    assign pac_ack = busy & owner[2] & sd_ack;

endmodule
