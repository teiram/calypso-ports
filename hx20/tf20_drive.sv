// tf20_drive.sv of the MiSTer core, that reads a cylinder in 16 transfers: the io controller only
// sends one block in each.
//
// One SD-320 disk drive of the TF-20, with the disk in it.
//
// The disk is a raw image: 40 cylinders x 2 heads x 16 sectors x 256 bytes,
// in that order (327,680 bytes), on an hps_io virtual drive. The module shows
// the controller what passes under the head, one byte cell (32 us, 250
// kbit/s MFM) at a time. The track is laid out as the TF-20 formats it
// (Epson TF-20 Technical Manual, 4.1.4):
//
//   80 x 4E, 12 x 00, 3 x C2, FC, 50 x 4E                         146 bytes
//   16 sectors of 369 bytes:
//     0 sync 12 | 12 A1 x3, FE | 16 C H R N | 20 CRC 2 | 22 gap 22 |
//     44 sync 12 | 56 A1 x3, FB | 60 data 256 | 316 CRC 2 | 318 gap 51
//   gap up to the index hole, 6250 bytes in all (300 rpm)
//
// An image holds only the data, so every disk has these IDs: C and H as the
// place on the disk, R = 1..16, N = 1.
//
// The cylinder under the heads is kept in a buffer. Reading it from the SD
// card has no counterpart in the drive: the disk stands still meanwhile, so
// that a slow card costs time but never a sector. Sectors that were written
// go back to the card at once.
module tf20_drive #(
    parameter integer CELL_CLKS   = 1600,        // 32 us
    parameter integer SPINUP_CLKS = 25_000_000,  // motor start time 0.5 s
    parameter integer SETTLE_CLKS = 750_000      // settling time 15 ms
) (
    input  wire        clk,

    input  wire        img_mounted,
    input  wire        img_readonly,
    input  wire [63:0] img_size,
    output reg  [31:0] sd_lba,
    output reg         sd_rd,
    output reg         sd_wr,
    input  wire        sd_ack,
    input  wire [8:0]  sd_buff_addr,
    input  wire [7:0]  sd_buff_dout,
    output wire [7:0]  sd_buff_din,
    input  wire        sd_buff_wr,

    input  wire        motor,
    input  wire        step,         // one clock: move the heads
    input  wire        step_in,      // 1: towards the centre (higher cylinder)
    input  wire        head,
    output wire        trk0,
    output wire        wprot,

    output wire        cell_end,     // one clock, at the end of a byte cell
    output wire        index,        // with cell_end: the index hole passed
    output reg         in_sector,    // the cell belongs to sector `sec`
    output reg  [3:0]  sec,          // 0..15
    output reg  [8:0]  off,          // place in the sector, 0..368
    output wire [5:0]  cyl,          // cylinder under the heads
    output wire [7:0]  rdata,        // data byte in this cell (off 60..315)
    input  wire        we,           // write a data byte
    input  wire [3:0]  wsec,
    input  wire [7:0]  waddr,
    input  wire [7:0]  wdata,
    input  wire        wdone,        // one clock: sector wsec was written

    output wire        busy          // writing to the SD card, or about to
);
    localparam [63:0] DISK_BYTES = 64'd327680;
    localparam [12:0] TRACK_END  = 13'd6249;
    localparam [12:0] PREAMBLE   = 13'd146;

    // ------------------------------------------------------------ the disk
    // Like the image itself, these stay as they are when the core resets.
    reg inserted = 1'b0, readonly = 1'b0;
    always @(posedge clk) if (img_mounted) begin
        inserted <= (img_size >= DISK_BYTES);
        readonly <= img_readonly;
    end
    assign wprot = inserted & readonly;

    // ----------------------------------------------------------- the heads
    // 40 cylinders are used; the stop is a little further in.
    reg [5:0] arm = 6'd0;
    assign cyl  = arm;
    assign trk0 = (arm == 6'd0);
    always @(posedge clk) if (step) begin
        if (step_in) begin if (arm != 6'd41) arm <= arm + 6'd1; end
        else if (arm != 6'd0) arm <= arm - 6'd1;
    end
    wire formatted = (arm < 6'd40);

    reg [$clog2(SETTLE_CLKS+1)-1:0] settle = '0;
    wire settled = (settle == '0);
    always @(posedge clk) begin
        if (step) settle <= SETTLE_CLKS[$clog2(SETTLE_CLKS+1)-1:0];
        else if (!settled) settle <= settle - 1'd1;
    end

    // ---------------------------------------------------- cylinder buffer
    reg        buf_valid = 1'b0;
    reg [5:0]  buf_cyl   = 6'd0;
    reg [15:0] dirty     = 16'd0;    // per 512-byte block
    wire       under_head = !formatted || (buf_valid && (buf_cyl == arm));

    localparam [1:0] C_IDLE = 2'd0, C_REQ = 2'd1, C_XFER = 2'd2;
    reg [1:0]  cst = C_IDLE;
    reg        c_wr = 1'b0;          // transfer direction: to the card
    reg        c_drop = 1'b0;        // the disk was changed meanwhile
    reg [3:0]  c_blk = 4'd0;
    initial begin sd_rd = 1'b0; sd_wr = 1'b0; sd_lba = 32'd0; end

    integer i;
    reg [3:0] first_dirty;
    always @(*) begin
        first_dirty = 4'd0;
        for (i = 15; i >= 0; i = i - 1) if (dirty[i]) first_dirty = i[3:0];
    end

    // One block in each transfer: a cylinder is read in 16 of them.
    assign busy = (|dirty) | (c_wr & (cst != C_IDLE));

    always @(posedge clk) begin
        case (cst)
            C_IDLE: begin
                c_drop <= 1'b0;
                if (inserted && |dirty) begin
                    c_wr   <= 1'b1;
                    c_blk  <= first_dirty;
                    dirty[first_dirty] <= 1'b0;
                    sd_lba <= {22'd0, buf_cyl, first_dirty};
                    sd_wr  <= 1'b1;
                    cst    <= C_REQ;
                end else if (inserted && settled && !under_head) begin
                    c_wr      <= 1'b0;
                    c_blk     <= 4'd0;
                    buf_valid <= 1'b0;
                    buf_cyl   <= arm;
                    sd_lba    <= {22'd0, arm, 4'd0};
                    sd_rd     <= 1'b1;
                    cst       <= C_REQ;
                end
            end
            C_REQ: if (sd_ack) begin
                sd_rd <= 1'b0;
                sd_wr <= 1'b0;
                cst   <= C_XFER;
            end
            C_XFER: if (!sd_ack) begin
                cst <= C_IDLE;
                if (!c_wr && !c_drop) begin
                    if (&c_blk) begin
                        buf_valid <= 1'b1;
                    end else begin
                        c_blk       <= c_blk + 4'd1;
                        sd_lba[3:0] <= c_blk + 4'd1;
                        sd_rd       <= 1'b1;
                        cst         <= C_REQ;
                    end
                end
            end
            default: cst <= C_IDLE;
        endcase
        // Later statements win: a sector finished while its block is sent
        // is sent again.
        if (wdone) dirty[{head, wsec[3:1]}] <= 1'b1;
        if (img_mounted) begin
            dirty     <= 16'd0;
            buf_valid <= 1'b0;
            c_drop    <= 1'b1;
        end
    end

    // Data place in the track that comes next, so that rdata is ready.
    wire [7:0] raddr = off[7:0] - 8'd60;
    tf20_dpram #(.AW(13)) cylbuf (
        .clk(clk),
        .a_addr({c_blk, sd_buff_addr}),
        .a_we(sd_buff_wr & sd_ack & ~c_wr),
        .a_d(sd_buff_dout),
        .a_q(sd_buff_din),
        .b_addr(we ? {head, wsec, waddr} : {head, sec, raddr}),
        .b_we(we),
        .b_d(wdata),
        .b_q(rdata)
    );

    // ------------------------------------------------------------ rotation
    reg [$clog2(SPINUP_CLKS+1)-1:0] spin = '0;
    wire at_speed = (spin == SPINUP_CLKS[$clog2(SPINUP_CLKS+1)-1:0]);
    always @(posedge clk) begin
        if (!motor)         spin <= '0;
        else if (!at_speed) spin <= spin + 1'd1;
    end

    wire turning = at_speed && inserted && under_head;
    reg [$clog2(CELL_CLKS)-1:0] cell_cnt = '0;
    reg [12:0] pos = 13'd0;
    assign cell_end = turning && (cell_cnt == CELL_CLKS[$clog2(CELL_CLKS)-1:0] - 1'd1);
    assign index    = cell_end && (pos == TRACK_END);
    initial begin in_sector = 1'b0; sec = 4'd0; off = 9'd0; end
    always @(posedge clk) begin
        if (turning) cell_cnt <= cell_end ? '0 : cell_cnt + 1'd1;
        if (cell_end) begin
            pos <= index ? 13'd0 : pos + 13'd1;
            if (index) begin
                in_sector <= 1'b0;
            end else if (pos == PREAMBLE - 13'd1) begin
                in_sector <= formatted;
                sec       <= 4'd0;
                off       <= 9'd0;
            end else if (off == 9'd368) begin
                off <= 9'd0;
                sec <= sec + 4'd1;
                if (sec == 4'd15) in_sector <= 1'b0;
            end else begin
                off <= off + 9'd1;
            end
        end
    end
endmodule

// Dual-port block RAM, one clock.
module tf20_dpram #(parameter integer AW = 13) (
    input  wire          clk,
    input  wire [AW-1:0] a_addr,
    input  wire          a_we,
    input  wire [7:0]    a_d,
    output reg  [7:0]    a_q,
    input  wire [AW-1:0] b_addr,
    input  wire          b_we,
    input  wire [7:0]    b_d,
    output reg  [7:0]    b_q
);
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] mem [0:(1<<AW)-1];
    always @(posedge clk) begin
        if (a_we) begin mem[a_addr] <= a_d; a_q <= a_d; end
        else a_q <= mem[a_addr];
    end
    always @(posedge clk) begin
        if (b_we) begin mem[b_addr] <= b_d; b_q <= b_d; end
        else b_q <= mem[b_addr];
    end
endmodule
