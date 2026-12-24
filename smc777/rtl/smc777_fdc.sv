// Floppy interface of the SMC-777, with the controller of common/floppy
//
//   30-33 MB8877A: status and command, track, sector, data
//   34    write: bit 0 drive. Read: bit 7 interrupt request, bit 6 data request (inverted)

module smc777_fdc(
    input clk_sys,
    input reset,
    input fast,

    input [7:0] io_addr,
    input io_rd,
    input io_wr,
    input [7:0] io_dout,
    output [7:0] io_din,

    input [1:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output busy
);

    wire [7:0] dout;
    wire drq;
    wire intrq;

    assign io_din = io_addr[2] ? {intrq, ~drq, 6'd0} : dout;
    assign busy = |sd_rd | |sd_wr | sd_ack;

    floppy #(
        .CLK_HZ(32_160_000),
        .INVERTED(0),
        .ONE_DRIVE_BIT(1),
        .CYLINDERS(1),
        .CRC_ERRORS(1),
        .READ_TRACK(1)
    ) floppy(
        .clk(clk_sys),
        .reset(reset),
        .fast(fast),

        .sel(io_addr[7:3] == 5'b00110),
        .addr(io_addr[2:0]),
        .rd(io_rd),
        .wr(io_wr),
        .din(io_dout),
        .dout(dout),
        .int_n(),
        .drq(drq),
        .intrq(intrq),
        .motor(),

        .img_mounted(img_mounted),
        .img_size(img_size),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

endmodule
