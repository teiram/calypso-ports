// Floppy interface: a MB8876, with the bus inverted, the drive and the side registers. There is a
// controller for each drive, as it keeps the table of sectors of its image.

module floppy(
    input clk, // 32 MHz
    input reset,

    input cs, // D8 to DF
    input rd,
    input wr,
    input [2:0] addr,
    input [7:0] din,
    output [7:0] dout,
    output motor,

    input [1:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba[2],
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input [1:0] sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din[2],
    input sd_buff_wr
);

    reg [4:0] ce_cnt;
    reg ce_1m;
    wire [1:0] prepare;
    wire ce = ce_1m | (|prepare); // the tables are made at full speed

    initial ce_cnt = 5'd0;

    always @(posedge clk) begin
        ce_cnt <= ce_cnt + 5'd1;
        ce_1m <= &ce_cnt;
    end

    /////////////////  BUS  /////////////////

    reg motor_on;
    reg [1:0] drive;
    reg side;
    reg old_rd;
    reg old_wr;
    reg acc_rd;
    reg acc_wr;
    reg [1:0] acc_addr;
    reg [7:0] acc_din;
    wire chip = cs & ~addr[2];

    assign motor = motor_on;

    always @(posedge clk) begin
        old_rd <= chip & rd;
        old_wr <= cs & wr;
        if (reset) begin
            {motor_on, drive, side} <= 4'd0;
            {acc_rd, acc_wr} <= 2'd0;
        end else begin
            if (ce)
                {acc_rd, acc_wr} <= 2'd0;
            if (chip & rd & ~old_rd)
                acc_addr <= addr[1:0];
            // the controller goes to the next byte when the read ends
            if (old_rd & ~(chip & rd))
                acc_rd <= 1'b1;
            if (cs & wr & ~old_wr) begin
                if (chip) begin
                    acc_addr <= addr[1:0];
                    acc_din <= ~din;
                    acc_wr <= 1'b1;
                end else if (addr[1:0] == 2'd0) begin
                    motor_on <= din[7];
                    drive <= din[1:0];
                end else if (addr[1:0] == 2'd1) begin
                    side <= din[0];
                end
            end
        end
    end

    /////////////////  DRIVES  /////////////////

    wire [7:0] q[2];
    assign dout = addr[2] ? 8'hff : drive[1] ? 8'h7f : ~q[drive[0]];

    genvar i;
    generate
        for (i = 0; i < 2; i = i + 1) begin : drives
            reg mounted;
            reg old_mount;
            reg scanning;
            reg old_prepare;
            wire sel = drive == i;
            wire protect;

            initial {mounted, scanning} = 2'd0;

            always @(posedge clk) begin
                old_mount <= img_mounted[i];
                old_prepare <= prepare[i];
                if (img_mounted[i]) begin
                    mounted <= |img_size;
                    scanning <= |img_size;
                end else if (old_prepare & ~prepare[i]) begin
                    scanning <= 1'b0;
                end
            end

            wd1793 #(
                .RWMODE(1),
                .EDSK(1))
            wd1793(
                .clk_sys(clk),
                .ce(ce),
                .reset(reset),
                .io_en(1'b1),
                .rd(acc_rd & sel),
                // one chip in the computer: both know its registers, the selected one works
                .wr(acc_wr & (sel | acc_addr != 2'd0)),
                .addr(acc_addr),
                .din(acc_din),
                .dout(q[i]),
                .drq(),
                .intrq(),
                .busy(),

                .wp(protect),
                .fmt_wp(protect),
                .size_code(3'd1),
                .layout(1'b0),
                .side(side),
                .ready(mounted & ~scanning & motor_on),

                .img_mounted(img_mounted[i]),
                .img_size(img_size[19:0]),
                .img_size_id(img_size[23:0]),
                .disk_index(3'd0),
                .prepare(prepare[i]),
                .sd_lba(sd_lba[i]),
                .sd_rd(sd_rd[i]),
                .sd_wr(sd_wr[i]),
                .sd_ack(sd_ack[i]),
                .sd_buff_addr(sd_buff_addr),
                .sd_buff_dout(sd_buff_dout),
                .sd_buff_din(sd_buff_din[i]),
                .sd_buff_wr(sd_buff_wr),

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

endmodule
