//
// cpm_floppy.sv
//
// Disk controller of the CP/M cartridge: WD1793 and two drives, each with its own
// WD1793 on the SD image. Disks of 400 KB: 40 tracks, 2 sides, 10 sectors of 512 bytes.
//
//  10 - 13  WD1793
//  14       write: 0 drive, 1 side
//           read:  7 DRQ, 6 INTRQ, 1 disk in drive B, 0 disk in drive A
//

module cpm_floppy(
    input clk,
    input cen,
    input reset,

    input sel,
    input [2:0] addr,
    input rd,
    input wr,
    input [7:0] din,
    output [7:0] dout,

    input [1:0] img_mounted,
    input [63:0] img_size,

    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr
);

reg drive;
reg side;

always @(posedge clk) begin
    if (reset)
        {side, drive} <= 0;
    else if (sel & wr & addr == 3'd4)
        {side, drive} <= din[1:0];
end

reg [1:0] mounted = 0;
reg [1:0] mounted_last = 0;

always @(posedge clk) begin
    mounted_last <= img_mounted;
    if (~mounted_last[0] & img_mounted[0]) mounted[0] <= |img_size;
    if (~mounted_last[1] & img_mounted[1]) mounted[1] <= |img_size;
end

wire [7:0] fdc_dout[2];
wire [1:0] drq;
wire [1:0] intrq;

wire [31:0] lba[2];
wire [1:0] f_rd;
wire [1:0] f_wr;
wire [7:0] f_din[2];
wire [1:0] f_ack;
wire [1:0] f_strobe;
wire [8:0] f_addr[2];

genvar i;
generate
    for (i = 0; i < 2; i = i + 1) begin : drives
        wd1793 #(
            .RWMODE(1),
            .EDSK(0))
        wd1793(
            .clk_sys(clk),
            .ce(cen),
            .reset(reset),
            .io_en(drive == i),
            .rd(sel & rd & ~addr[2]),
            .wr(sel & wr & ~addr[2]),
            .addr(addr[1:0]),
            .din(din),
            .dout(fdc_dout[i]),
            .drq(drq[i]),
            .intrq(intrq[i]),
            .busy(),

            .wp(1'b0),

            .size_code(3'd4),
            .layout(1'b0),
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

assign dout = addr[2] ? {drq[drive], intrq[drive], 4'd0, mounted} : fdc_dout[drive];

endmodule
