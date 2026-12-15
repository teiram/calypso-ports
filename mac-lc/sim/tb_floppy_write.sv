`timescale 1ns/1ps
// floppy_sd write path: a data field made by the GCR track encoder from random data is
// written back through the decoder; the block must reach the buffer and then the image.
//   iverilog -g2012 -o tb tb_floppy_write.sv ../rtl/floppy_sd.sv \
//       ../floppy_track_encoder.v && vvp tb [+corrupt | +early | +collide]
// +collide: as +early, but the first field goes to the block loading first, and the card
// read outlasts the gap to the second field
module tb;
reg clk = 0;
always #5 clk = ~clk;

// image: 800K, random
reg [7:0] img [0:819199];
reg [7:0] src [0:819199];
integer i, errors = 0;

// ---- encoder: track 0, side 1 ----
wire [21:0] enc_addr;
wire [7:0] enc_out;
reg enc_ready = 0;
reg enc_rst = 1;
floppy_track_encoder enc(.clk(clk), .ready(enc_ready), .rst(enc_rst), .side(1'b1), .sides(1'b1),
    .track(7'd0), .addr(enc_addr), .bad(1'b0), .idata(src[enc_addr]), .odata(enc_out));

// ---- device ----
reg img_mounted = 0;
wire sd_rd, sd_wr;
reg sd_ack = 0;
wire [31:0] sd_lba;
reg [8:0] sd_buff_addr = 0;
reg [7:0] sd_buff_dout = 0;
wire [7:0] sd_buff_din;
reg sd_buff_wr = 0;
reg [21:0] addr = 22'd13 * 512;
integer rd_wait = 20;
reg wr_mode = 0;
// the SWIM's fetch slot: 4 clocks every 64
reg [5:0] sc = 0;
always @(posedge clk) sc <= sc + 1;
wire slot = sc < 4;
reg wr_stb = 0;
reg [7:0] wr_byte = 0;
wire insert, wp, ack;
wire [7:0] data;

reg rst = 1;
floppy_sd #(.CLK_HZ(100_000)) dut(.clk(clk), .reset(rst), .img_mounted(img_mounted), .img_size(64'd819200),
    .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_lba(sd_lba), .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
    .insert(insert), .sides(), .mfm(), .hd(), .wp(wp), .eject(1'b0), .addr(addr), .slot(slot),
    .ack(ack), .data(data), .bad(), .wr_mode(wr_mode), .wr_stb(wr_stb), .wr_byte(wr_byte),
    .mfm_wr_mode(1'b0), .mfm_wr_hold(), .mfm_wr_stb(1'b0), .mfm_wr_byte(8'd0), .mfm_wr_mark(1'b0), .mfm_wr_crc(1'b0));

// ---- SD card: reads and writes of 512 bytes ----
integer writes = 0, wr_lba = -1;
always @(posedge clk) begin : sd
    integer k, lba;
    reg w;
    if (sd_rd || sd_wr) begin
        lba = sd_lba;
        w = sd_wr;
        repeat (w ? 20 : rd_wait) @(posedge clk);
        sd_ack <= 1;
        repeat (5) @(posedge clk);
        if (w) begin
            writes = writes + 1;
            wr_lba = lba;
            for (k = 0; k < 512; k = k + 1) begin
                sd_buff_addr <= k;
                // user_io: the next byte is taken at its bit 7, 6 clocks or more later
                repeat (6) @(posedge clk);
                img[lba * 512 + k] = sd_buff_din;
                repeat (2) @(posedge clk);
            end
        end else begin
            for (k = 0; k < 512; k = k + 1) begin
                sd_buff_addr <= k;
                sd_buff_dout <= img[lba * 512 + k];
                sd_buff_wr <= 1;
                @(posedge clk);
                sd_buff_wr <= 0;
                repeat (3) @(posedge clk);
            end
        end
        sd_ack <= 0;
        sd_buff_addr <= 0;
        repeat (5) @(posedge clk);
    end
end

// ---- the encoded stream, one byte per call ----
reg [7:0] stream [0:20000];
integer n = 0;
task enc_byte;
    begin
        stream[n] = enc_out;
        n = n + 1;
        @(posedge clk) enc_ready <= 1;
        @(posedge clk) enc_ready <= 0;
        repeat (2) @(posedge clk);
    end
endtask

integer start1, start, k, fields, early, b, blkn, nblk;
integer exp_blk [0:1];
initial begin
    early = $test$plusargs("early") || $test$plusargs("collide");
    if ($test$plusargs("collide")) begin
        addr = 22'd12 * 512;
        rd_wait = 50000;
    end
    for (i = 0; i < 819200; i = i + 1) begin
        img[i] = $random;
        src[i] = $random;
    end
    repeat (10) @(posedge clk);
    rst <= 0;

    // encode 2 sectors of side 1 (sectors 0 and 2, blocks 12 and 14) from the new data
    @(posedge clk) enc_rst <= 0;
    for (i = 0; i < 2100; i = i + 1)
        enc_byte;
    fields = 0;
    start = -1;
    for (i = 0; i < n - 2 && start < 0; i = i + 1)
        if (stream[i] == 8'hd5 && stream[i + 1] == 8'haa && stream[i + 2] == 8'had) begin
            fields = fields + 1;
            if (fields == 1)
                start1 = i;
            if (fields == 2)
                start = i;
        end
    $display("data fields at %0d and %0d, sector bytes %h %h", start1, start, stream[start1 + 3], stream[start + 3]);

    // +corrupt: one data nibble replaced by another valid one, the checksum must fail
    if ($test$plusargs("corrupt"))
        stream[start + 300] = stream[start + 300] == 8'h96 ? 8'h97 : 8'h96;

    // mount; the track loads first, or (+early, like a format right after a seek)
    // both fields are written while it loads
    img_mounted <= 1;
    @(posedge clk) img_mounted <= 0;
    if (early) begin
        wait (dut.buf_ok);
        $display("writing while the track loads (valid %h)", dut.buf_valid);
    end else begin
        wait (dut.buf_ok && dut.buf_valid == {12'd0, 24'hffffff});
        $display("track loaded: start %0d len %0d", dut.buf_start, dut.buf_len);
    end

    // sync bytes, the field(s), trailer
    @(posedge clk) wr_mode <= 1;
    for (k = (early ? start1 : start) - 6; k < start + 3 + 1 + 699 + 4 + 3; k = k + 1) begin
        @(posedge clk) begin
            wr_stb <= 1;
            wr_byte <= k < start1 ? 8'hff : stream[k];
        end
        @(posedge clk) wr_stb <= 0;
        // the Mac: 16 us a byte, about 520 clocks
        repeat (38) @(posedge clk);
    end
    @(posedge clk) wr_mode <= 0;
    if (early) $display("written, valid %h", dut.buf_valid);

    if ($test$plusargs("corrupt")) begin
        repeat (20000) @(posedge clk);
        if (dut.buf_dirty == 0 && writes == 0 && !dut.commit) $display("PASS (rejected)");
        else $display("FAIL: corrupt field committed");
        $finish;
    end

    // written back, buffer and image
    nblk = early ? 2 : 1;
    exp_blk[0] = 14;
    exp_blk[1] = 12;
    wait (writes == nblk && !sd_ack && dut.buf_dirty == 0 && !dut.copying);
    repeat (10) @(posedge clk);
    $display("written back: %0d blocks, last lba %0d", writes, wr_lba);
    for (b = 0; b < nblk; b = b + 1) begin
        blkn = exp_blk[b];
        for (k = 0; k < 512; k = k + 1) begin
            if (dut.track_buf[blkn * 512 + k] !== src[blkn * 512 + k]) begin
                if (errors < 5) $display("block %0d buffer byte %0d: %h, expected %h", blkn, k, dut.track_buf[blkn * 512 + k], src[blkn * 512 + k]);
                errors = errors + 1;
            end
            if (img[blkn * 512 + k] !== src[blkn * 512 + k]) begin
                if (errors < 10) $display("block %0d image byte %0d: %h, expected %h", blkn, k, img[blkn * 512 + k], src[blkn * 512 + k]);
                errors = errors + 1;
            end
        end
    end
    // the rest of the track as it was loaded
    wait (dut.buf_valid[23:0] == 24'hffffff && dut.state == 0);
    for (k = 0; k < 24 * 512; k = k + 1)
        if (k / 512 != 12 && k / 512 != 14 && dut.track_buf[k] !== img[k]) begin
            if (errors < 15) $display("buffer byte %0d: %h, image %h", k, dut.track_buf[k], img[k]);
            errors = errors + 1;
        end

    if (errors == 0) $display("PASS");
    else $display("FAIL: %0d errors", errors);
    $finish;
end

initial begin
    #200000000;
    $display("FAIL: timeout (dirty %h writes %0d state %0d fmt %0d ok %b valid %h start %0d)", dut.buf_dirty, writes, dut.state, dut.fmt, dut.buf_ok, dut.buf_valid, dut.buf_start);
    $finish;
end
endmodule
