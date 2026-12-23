// Pasopia 7 floppy: the uPD765 of the core, with two drives of D88 images.
//   E0h write   TC off          E2h write   TC on (the end of a transfer)
//   E4h/E5h     uPD765 main status / data
//   E6h write   bit 7 resets the uPD765, bit 6 motor (on)
//   E6h read    bit 7 the uPD765's INT, the rest 0

module p7_fdd #(
    parameter CLK_HZ = 57_000_000
) (
    input clk,
    input reset,

    // the I/O of the CPU: wr at the start of a write, rd_end at the end of a read
    input [7:0] port,
    input wr,
    input rd_end,
    input [7:0] din,
    output reg [7:0] dout,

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

    output reg motor,
    output busy
);

    wire sel_fdc = port[7:1] == 7'b1110010;
    reg fdc_reset;
    reg tc;
    wire fdc_int;
    wire [7:0] fdc_dout;

    always @(posedge clk) begin
        fdc_reset <= 1'b0;
        tc <= 1'b0;
        if (reset) begin
            motor <= 1'b0;
        end else if (wr) begin
            if (port == 8'he2)
                tc <= 1'b1;
            if (port == 8'he6) begin
                fdc_reset <= din[7];
                motor <= din[6];
            end
        end
    end

    always @(*) begin
        dout = 8'hff;
        if (sel_fdc)
            dout = fdc_dout;
        else if (port == 8'he6)
            dout = {fdc_int, 7'd0};
    end

    wire drive;
    wire [19:0] addr;
    wire disk_rd;
    wire disk_we;
    wire [7:0] disk_d;
    wire [7:0] disk_q;
    wire disk_done;
    wire [1:0] disk_ready;
    wire [1:0] disk_protect;

    d88_disks #(
        .CLK_HZ(CLK_HZ))
    d88_disks(
        .clk(clk),

        .img_mounted(img_mounted),
        .img_size(img_size),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr),

        .drive(drive),
        .addr(addr),
        .rd(disk_rd),
        .we(disk_we),
        .d(disk_d),
        .q(disk_q),
        .done(disk_done),
        .ready(disk_ready),
        .protect(disk_protect)
    );

    upd765_lite #(
        .CLK_HZ(CLK_HZ))
    fdc(
        .clk(clk),
        .reset(reset | fdc_reset),
        .a0(port[0]),
        .rd(rd_end & sel_fdc),
        .wr(wr & sel_fdc),
        .din(din),
        .dout(fdc_dout),
        .tc(tc),
        .int_o(fdc_int),
        .exec(busy),
        .drq_o(),
        .msr_o(),
        .res_int(),

        .m_drv(drive),
        .m_addr(addr),
        .m_rd(disk_rd),
        .m_q(disk_q),
        .m_done(disk_done),
        .m_we(disk_we),
        .m_d(disk_d),
        .m_ready(disk_ready),
        .m_wprot(disk_protect)
    );

endmodule
