// The Quick Disk (image 0) and the floppy drives (1 and 2) share the interface of the SD card

module sd_mux(
    input clk,

    input [31:0] qd_lba,
    input qd_rd,
    input qd_wr,
    input [7:0] qd_din,
    output qd_ack,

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
    wire qd_ask = qd_rd | qd_wr;
    wire fd_ask = |fd_rd | |fd_wr;

    initial {busy, floppy} = 2'd0;

    always @(posedge clk) begin
        if (~busy) begin
            if (~sd_ack & (qd_ask | fd_ask)) begin
                busy <= 1'b1;
                floppy <= ~qd_ask;
            end
        end else if (~sd_ack & ~(floppy ? fd_ask : qd_ask)) begin
            busy <= 1'b0;
        end
    end

    assign sd_lba = floppy ? fd_lba : qd_lba;
    assign sd_din = floppy ? fd_din : qd_din;
    assign sd_rd = ~busy ? 3'd0 : floppy ? {fd_rd, 1'b0} : {2'd0, qd_rd};
    assign sd_wr = ~busy ? 3'd0 : floppy ? {fd_wr, 1'b0} : {2'd0, qd_wr};
    assign qd_ack = busy & ~floppy & sd_ack;
    assign fd_ack = busy & floppy & sd_ack;

endmodule
