// Floppy controller board CAVC 01: FD1791 (one WD1793 per drive on the SD images), the board
// register at 54h and the wait logic that holds the CPU on FDC data accesses until DRQ or INTRQ.
// Images: 40 tracks x 16 sectors x 256 bytes; double-sided images interleave the sides per track.
//   54h read:  7 DRQ, 6 INTRQ, 5 /head loaded, 3 drive 2 not ready, 2 drive 1 not ready, 1 WP
//   54h write: 7 = 0 selects drive 1, 6 = 0 drive 2 (with 7 = 1), 4 motor off, 2 = 0 side 1

module floppy #(
    parameter CLK_HZ = 48_000_000
) (
    input clk,
    input reset,
    input ce,

    input sel,
    input [2:0] addr,
    input rd,
    input wr,
    input [7:0] din,
    output [7:0] dout,
    output wait_n,

    input [1:0] img_mounted,
    input [63:0] img_size,
    input wp,

    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output [1:0] motor
);

    ///////////////////   BOARD REGISTER   ///////////////////

    reg [7:0] ctl;

    always @(posedge clk) begin
        if (reset) begin
            ctl <= 8'hD4;
        end else if (sel && wr && addr == 3'd4) begin
            ctl <= din;
        end
    end

    // FDC accesses go to the selected drive, to drive 1 when none is selected
    wire drv = ctl[7] & ~ctl[6];
    wire side = ~ctl[2];

    reg [1:0] mounted;

    always @(posedge clk) begin
        reg [1:0] old_mounted;
        old_mounted <= img_mounted;
        if (~old_mounted[0] & img_mounted[0]) mounted[0] <= |img_size;
        if (~old_mounted[1] & img_mounted[1]) mounted[1] <= |img_size;
    end

    // single-sided images (160 KB) keep side 0 only, double-sided ones interleave the sides
    wire layout = (img_size[19:0] <= 20'd163840);

    ///////////////////   FD1791   ///////////////////

    wire fdc_rd = sel & rd & ~addr[2];
    wire fdc_wr = sel & wr & ~addr[2];

    wire [7:0] fdc_dout[2];
    wire [1:0] drq;
    wire [1:0] intrq;
    wire [1:0] busy;

    wire [31:0] lba[2];
    wire [1:0] f_rd;
    wire [1:0] f_wr;
    wire [7:0] f_din[2];
    wire [1:0] f_ack;
    wire [1:0] f_strobe;
    wire [8:0] f_addr[2];

    genvar i;
    generate
        for (i = 0; i < 2; i = i + 1) begin : fdc
            wd1793 #(
                .RWMODE(1),
                .EDSK(0))
            wd1793(
                .clk_sys(clk),
                .ce(ce),
                .reset(reset),
                .io_en(drv == i),
                .rd(fdc_rd),
                .wr(fdc_wr),
                .addr(addr[1:0]),
                .din(din),
                .dout(fdc_dout[i]),
                .drq(drq[i]),
                .intrq(intrq[i]),
                .busy(busy[i]),

                .wp(wp),

                .size_code(3'd1),
                .layout(layout),
                .side(side),
                .ready(mounted[i]),

                .img_mounted(img_mounted[i]),
                .img_mounted_overide(1'b0),
                .img_size(img_size),
                .prepare(),
                .sd_lba(lba[i]),
                .sd_rd(f_rd[i]),
                .sd_wr(f_wr[i]),
                .sd_ack(f_ack[i]),
                .sd_buff_addr(f_addr[i]),
                .sd_buff_dout(sd_buff_dout),
                .sd_buff_din(f_din[i]),
                .sd_buff_wr(f_strobe[i]),

                .input_active(1'b0),
                .input_addr(20'd0),
                .input_data(8'd0),
                .input_wr(1'b0),
                .buff_addr(),
                .buff_read(),
                .buff_din(8'd0)
            );
        end
    endgenerate

    sd_mux sd_mux(
        .clk(clk),
        .reset(reset),

        .lba0(lba[0]),
        .rd0(f_rd[0]),
        .wr0(f_wr[0]),
        .din0(f_din[0]),
        .ack0(f_ack[0]),
        .strobe0(f_strobe[0]),
        .addr0(f_addr[0]),

        .lba1(lba[1]),
        .rd1(f_rd[1]),
        .wr1(f_wr[1]),
        .din1(f_din[1]),
        .ack1(f_ack[1]),
        .strobe1(f_strobe[1]),
        .addr1(f_addr[1]),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_din(sd_buff_din),
        .sd_ack(sd_ack),
        .sd_dout_strobe(sd_buff_wr),
        .sd_buff_addr(sd_buff_addr)
    );

    wire cur_drq = drq[drv];
    wire cur_intrq = intrq[drv];

    // /HLD: the head is loaded while a command runs. The MOS takes 54h = 00 as "no board" and
    // reports not ready, so with both drives ready this bit is what keeps the register non-zero.
    wire hld_n = ~busy[drv];

    assign dout = addr[2] ? {cur_drq, cur_intrq, hld_n, 1'b0, ~mounted[1], ~mounted[0], wp, 1'b0} : fdc_dout[drv];

    ///////////////////   WAIT   ///////////////////

    // data register accesses wait for DRQ or INTRQ; a timeout keeps a stray access from
    // hanging the CPU for good
    localparam WAIT_MAX = CLK_HZ / 4;

    wire data_acc = sel & (rd | wr) & (addr == 3'd3);
    reg [24:0] wait_cnt;

    always @(posedge clk) begin
        if (!data_acc)
            wait_cnt <= 25'd0;
        else if (wait_cnt != WAIT_MAX)
            wait_cnt <= wait_cnt + 25'd1;
    end

    assign wait_n = ~(data_acc & ~cur_drq & ~cur_intrq & (wait_cnt != WAIT_MAX));

    assign motor = {~ctl[4] & ~ctl[6] & ctl[7], ~ctl[4] & ~ctl[7]};

endmodule
