// The floppy drives (images 0 and 1) and the tape (image 2) share the interface of the SD card

module sd_mux(
    input clk,

    input [31:0] tape_lba,
    input tape_rd,
    output tape_ack,

    input [31:0] fd_lba,
    input [1:0] fd_rd,
    input [1:0] fd_wr,
    input [7:0] fd_din,
    output fd_ack,

    output [31:0] sd_lba,
    output [2:0] sd_rd,
    output [2:0] sd_wr,
    output [7:0] sd_din,
    input sd_ack
);

    reg busy;
    reg floppy;
    wire fd_ask = |fd_rd | |fd_wr;

    initial {busy, floppy} = 2'd0;

    always @(posedge clk) begin
        if (~busy) begin
            if (~sd_ack & (tape_rd | fd_ask)) begin
                busy <= 1'b1;
                floppy <= ~tape_rd;
            end
        end else if (~sd_ack & ~(floppy ? fd_ask : tape_rd)) begin
            busy <= 1'b0;
        end
    end

    assign sd_lba = floppy ? fd_lba : tape_lba;
    assign sd_din = fd_din;
    assign sd_rd = ~busy ? 3'd0 : floppy ? {1'b0, fd_rd} : {tape_rd, 2'd0};
    assign sd_wr = ~busy | ~floppy ? 3'd0 : {1'b0, fd_wr};
    assign tape_ack = busy & ~floppy & sd_ack;
    assign fd_ack = busy & floppy & sd_ack;

endmodule
