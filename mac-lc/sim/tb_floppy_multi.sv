`timescale 1ns/1ps
// floppy_sd with consecutive sector writes, as HFS initialisation makes them: for each
// sector the driver finds its address field in the stream, then writes the data field
// (random data) straight after. Our encoder has no interleave, so the next sector's
// address field follows ~1 ms after the previous write. The encoder only moves on with a
// fetch ack, as in floppy.v.
//   iverilog -g2012 -o tbm tb_floppy_multi.sv ../rtl/floppy_sd.sv \
//       ../floppy_track_encoder.v && vvp tbm [+wr_us=N] [+rd_us=N] [+first=N] [+count=N]
//       [+settle_us=N]
// Every data field read back (not while writing) is decoded: one with a good checksum
// must hold its block's data (written or as loaded); spoiled ones are counted.
// +from79: the head sits on track 79 (loaded) first, then seeks to the first block's track
// and writes at once, as after a format's verify pass. Blocks are numbered from track 0
// (24 a track up to track 15).
module tb;
reg clk = 0;
always #15.385 clk = ~clk;      // 32.5 MHz
localparam integer US = 33;

integer wr_us, rd_us, poll_us, first, count, settle_us;

reg [7:0] img [0:819199];
reg [7:0] src [0:819199];
integer i, errors = 0;

wire [21:0] enc_addr;
wire [7:0] enc_out;
reg enc_ready = 0;
reg enc_rst = 1;
reg [6:0] track = 0;
reg side = 0;
wire [7:0] data;
floppy_track_encoder enc(.clk(clk), .ready(enc_ready), .rst(enc_rst), .side(side), .sides(1'b1),
    .track(track), .addr(enc_addr), .bad(dut.bad), .idata(data), .odata(enc_out));

reg [5:0] sc = 0;
always @(posedge clk) sc <= sc + 1;
wire slot = sc < 4;
wire ack;

reg acked = 0;
integer btimer = 0;
reg [7:0] rd_byte;
reg rd_new = 0;
always @(posedge clk) begin
    enc_ready <= 0;
    rd_new <= 0;
    if (enc_rst)
        acked <= 0;
    else if (slot && ack)
        acked <= 1;
    btimer <= btimer + 1;
    if (btimer >= 16 * US && acked) begin
        btimer <= 0;
        acked <= 0;
        enc_ready <= 1;
        rd_byte <= enc_out;
        rd_new <= 1;
    end
end

reg img_mounted = 0;
wire sd_rd, sd_wr;
reg sd_ack = 0;
wire [31:0] sd_lba;
reg [8:0] sd_buff_addr = 0;
reg [7:0] sd_buff_dout = 0;
wire [7:0] sd_buff_din;
reg sd_buff_wr = 0;
reg wr_mode = 0;
reg wr_stb = 0;
reg [7:0] wr_byte = 0;
reg rst = 1;

floppy_sd #(.CLK_HZ(32_500_000)) dut(.clk(clk), .reset(rst), .img_mounted(img_mounted), .img_size(64'd819200),
    .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_lba(sd_lba), .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
    .insert(), .sides(), .mfm(), .hd(), .wp(), .eject(1'b0), .addr(enc_addr), .slot(slot),
    .ack(ack), .data(data), .bad(), .wr_mode(wr_mode), .wr_stb(wr_stb), .wr_byte(wr_byte),
    .mfm_wr_mode(1'b0), .mfm_wr_hold(), .mfm_wr_stb(1'b0), .mfm_wr_byte(8'd0), .mfm_wr_mark(1'b0), .mfm_wr_crc(1'b0));

integer writes = 0, reads = 0;
always @(posedge clk) begin : sd
    integer k, lba;
    reg w;
    if (sd_rd || sd_wr) begin
        lba = sd_lba;
        w = sd_wr;
        repeat (poll_us * US) @(posedge clk);
        if (w) begin
            writes = writes + 1;
            sd_ack <= 1;
            for (k = 0; k < 512; k = k + 1) begin
                sd_buff_addr <= k;
                repeat (7) @(posedge clk);
                img[lba * 512 + k] = sd_buff_din;
                repeat (3) @(posedge clk);
            end
            repeat (wr_us * US) @(posedge clk);
        end else begin
            reads = reads + 1;
            repeat (rd_us * US) @(posedge clk);
            sd_ack <= 1;
            // user_io: the data bytes follow the command byte
            repeat (10) @(posedge clk);
            for (k = 0; k < 512; k = k + 1) begin
                sd_buff_addr <= k;
                sd_buff_dout <= img[lba * 512 + k];
                sd_buff_wr <= 1;
                @(posedge clk);
                sd_buff_wr <= 0;
                repeat (9) @(posedge clk);
            end
        end
        sd_ack <= 0;
        sd_buff_addr <= 0;
        repeat (5) @(posedge clk);
    end
end

function [7:0] gcr(input [5:0] v);
    reg [7:0] t [0:63];
    begin
        {t[0],t[1],t[2],t[3],t[4],t[5],t[6],t[7]} = {8'h96,8'h97,8'h9a,8'h9b,8'h9d,8'h9e,8'h9f,8'ha6};
        {t[8],t[9],t[10],t[11],t[12],t[13],t[14],t[15]} = {8'ha7,8'hab,8'hac,8'had,8'hae,8'haf,8'hb2,8'hb3};
        {t[16],t[17],t[18],t[19],t[20],t[21],t[22],t[23]} = {8'hb4,8'hb5,8'hb6,8'hb7,8'hb9,8'hba,8'hbb,8'hbc};
        {t[24],t[25],t[26],t[27],t[28],t[29],t[30],t[31]} = {8'hbd,8'hbe,8'hbf,8'hcb,8'hcd,8'hce,8'hcf,8'hd3};
        {t[32],t[33],t[34],t[35],t[36],t[37],t[38],t[39]} = {8'hd6,8'hd7,8'hd9,8'hda,8'hdb,8'hdc,8'hdd,8'hde};
        {t[40],t[41],t[42],t[43],t[44],t[45],t[46],t[47]} = {8'hdf,8'he5,8'he6,8'he7,8'he9,8'hea,8'heb,8'hec};
        {t[48],t[49],t[50],t[51],t[52],t[53],t[54],t[55]} = {8'hed,8'hee,8'hef,8'hf2,8'hf3,8'hf4,8'hf5,8'hf6};
        {t[56],t[57],t[58],t[59],t[60],t[61],t[62],t[63]} = {8'hf7,8'hf9,8'hfa,8'hfb,8'hfc,8'hfd,8'hfe,8'hff};
        gcr = t[v];
    end
endfunction

task put(input [7:0] b);
    begin
        @(posedge clk) begin
            wr_stb <= 1;
            wr_byte <= b;
        end
        @(posedge clk) wr_stb <= 0;
        repeat (16 * US - 2) @(posedge clk);
    end
endtask

// the data field of a block: 12 tag bytes (zero) and the block, Apple's 6-and-2 with
// the running checksum, as floppy_sd decodes it
task put_field(input integer blk, input [5:0] sec);
    reg [7:0] c1, c2, c3, b1, b2, b3, e1, e2, e3;
    reg c2x, c3x;
    integer g, n;
    begin
        put(8'hff); put(8'h3f); put(8'hcf); put(8'hf3); put(8'hfc); put(8'hff);
        put(8'hd5); put(8'haa); put(8'had); put(gcr(sec));
        c1 = 0; c2 = 0; c3 = 0; c2x = 0; c3x = 0;
        n = 0;
        for (g = 0; g < 175; g = g + 1) begin
            b1 = n < 12 ? 8'd0 : src[blk * 512 + n - 12]; n = n + 1;
            b2 = n < 12 ? 8'd0 : src[blk * 512 + n - 12]; n = n + 1;
            b3 = g == 174 ? 8'd0 : n < 12 ? 8'd0 : src[blk * 512 + n - 12]; n = n + 1;
            c1 = {c1[6:0], c1[7]};
            e1 = b1 ^ c1;
            {c3x, c3} = {1'b0, c3} + {1'b0, b1} + {8'd0, c1[0]};
            e2 = b2 ^ c3;
            {c2x, c2} = {1'b0, c2} + {1'b0, b2} + {8'd0, c3x};
            c3x = 0;
            e3 = b3 ^ c2;
            put(gcr({e1[7:6], e2[7:6], e3[7:6]}));
            put(gcr(e1[5:0]));
            put(gcr(e2[5:0]));
            if (g != 174) begin
                put(gcr(e3[5:0]));
                {c2x, c1} = {1'b0, c1} + {1'b0, b3} + {8'd0, c2x};
                c2x = 0;
            end
        end
        put(gcr({c3[7:6], c2[7:6], c1[7:6]}));
        put(gcr(c3[5:0]));
        put(gcr(c2[5:0]));
        put(gcr(c1[5:0]));
        put(8'hde); put(8'haa); put(8'hff);
    end
endtask

// wait for the address field of a sector on this side, up to 2 revolutions of nibbles
integer after, nib, gap, maxgap;
reg [23:0] hist;
reg [5:0] got;
task find(input [5:0] sec, output ok);
    begin
        ok = 0;
        after = 0;
        hist = 0;
        nib = 0;
        gap = 0;
        while (!ok && nib < 20000) begin
            @(posedge clk);
            gap = gap + 1;
            if (rd_new) begin
                if (gap > maxgap) maxgap = gap;
                gap = 0;
                nib = nib + 1;
                hist = {hist[15:0], rd_byte};
                if (after == 2) begin
                    for (i = 0; i < 64; i = i + 1)
                        if (gcr(i) == rd_byte) got = i;
                end
                // the rest of the address field: side, format, checksum, DE AA
                if (after == 7 && got == sec)
                    ok = 1;
                after = after == 0 ? 0 : after + 1;
                if (hist[23:8] == 16'hd5aa && hist[7:0] == 8'h96)
                    after = 1;
            end
        end
    end
endtask

// ---- read side: decode the fields the encoder sends ----
reg [7:0] orig [0:819199];
reg written [0:1599];
integer rd_good = 0, rd_bad = 0, rd_wrong = 0;
reg [15:0] rh;
integer rstate = 0, rpos, rgrp, rn, rsec = -1, rtrk, rside, rcnt, rwrong;
reg [7:0] r1, r2, r3, rhi8;
reg [5:0] rhi;
reg [7:0] k1, k2, k3;
reg k2x, k3x;
reg [7:0] rbuf [0:523];
// first block of a track side, 800K
function integer lba_of(input integer t, input integer sd, input integer sc);
    integer q, base;
    begin
        base = 0;
        for (q = 0; q < t; q = q + 1)
            base = base + 2 * (12 - q / 16);
        lba_of = base + sd * (12 - t / 16) + sc;
    end
endfunction
function [6:0] ungcr(input [7:0] x);
    integer q;
    begin
        ungcr = 0;
        for (q = 0; q < 64; q = q + 1)
            if (gcr(q) == x) ungcr = {1'b1, q[5:0]};
    end
endfunction
always @(posedge clk) begin : rdec
    reg [6:0] u;
    integer blkn, z;
    if (rd_new && !wr_mode) begin
        u = ungcr(rd_byte);
        case (rstate)
        0: begin
            if (rh == 16'hd5aa && rd_byte == 8'h96) rstate = 10;
            if (rh == 16'hd5aa && rd_byte == 8'had) rstate = 1;
        end
        10: begin rtrk = u[5:0]; rstate = 11; end
        11: begin rsec = u[5:0]; rstate = 12; end
        12: begin rside = u[5]; rtrk = rtrk + (u[0] ? 64 : 0); rstate = 0; end
        1: begin
            rstate = u[6] ? 2 : 0;
            rpos = 0; rgrp = 0; rn = 0;
            k1 = 0; k2 = 0; k3 = 0; k2x = 0; k3x = 0;
        end
        2: begin
            if (!u[6]) rstate = 0;
            else begin
                case (rpos)
                0: rhi = u[5:0];
                1: begin
                    k1 = {k1[6:0], k1[7]};
                    r1 = {rhi[5:4], u[5:0]} ^ k1;
                    rbuf[rn] = r1; rn = rn + 1;
                    {k3x, k3} = {1'b0, k3} + {1'b0, r1} + {8'd0, k1[0]};
                end
                2: begin
                    r2 = {rhi[3:2], u[5:0]} ^ k3;
                    rbuf[rn] = r2; rn = rn + 1;
                    {k2x, k2} = {1'b0, k2} + {1'b0, r2} + {8'd0, k3x};
                    k3x = 0;
                    if (rgrp == 174) begin rstate = 3; rcnt = 0; end
                end
                3: begin
                    r3 = {rhi[1:0], u[5:0]} ^ k2;
                    rbuf[rn] = r3; rn = rn + 1;
                    k1 = k1 + r3 + {7'd0, k2x};
                    k2x = 0;
                    rgrp = rgrp + 1;
                end
                endcase
                rpos = rpos == 3 ? 0 : rpos + 1;
            end
        end
        3: begin
            rhi8 = rcnt == 0 ? {k3[7:6], k2[7:6], k1[7:6]} : rcnt == 1 ? k3[5:0] : rcnt == 2 ? k2[5:0] : k1[5:0];
            if (!u[6] || u[5:0] != rhi8[5:0]) begin
                rd_bad = rd_bad + 1;
                rstate = 0;
            end else if (rcnt == 3) begin
                rd_good = rd_good + 1;
                blkn = lba_of(rtrk, rside, rsec);
                rwrong = 0;
                for (z = 0; z < 512; z = z + 1)
                    if (rbuf[z + 12] != (written[blkn] ? src[blkn * 512 + z] : orig[blkn * 512 + z]))
                        rwrong = 1;
                if (rwrong) begin
                    if (rd_wrong < 2) begin
                        for (z = 0; z < 512 && rbuf[z + 12] == (written[blkn] ? src[blkn * 512 + z] : orig[blkn * 512 + z]); z = z + 1);
                        $display("  first wrong byte %0d: %h, expected %h; buffer %h; tags %h %h %h", z, rbuf[z + 12], orig[blkn * 512 + z], dut.track_buf[(blkn - dut.buf_start) * 512 + z], rbuf[0], rbuf[1], rbuf[11]);
                        $display("  read %h %h %h %h, orig %h %h %h %h, orig of block+1 %h %h", rbuf[12], rbuf[13], rbuf[14], rbuf[15], orig[blkn*512], orig[blkn*512+1], orig[blkn*512+2], orig[blkn*512+3], orig[blkn*512+512], orig[blkn*512+513]);
                    end
                    rd_wrong = rd_wrong + 1;
                    $display("%0t: GOOD CHECKSUM, WRONG DATA t%0d s%0d sector %0d (block %0d)", $time, rtrk, rside, rsec, blkn);
                end
                rstate = 0;
            end else
                rcnt = rcnt + 1;
        end
        endcase
        rh = {rh[7:0], rd_byte};
    end else if (wr_mode)
        rstate = 0;
end

integer b, s, k, lost;
reg ok;
initial begin
    if (!$value$plusargs("wr_us=%d", wr_us)) wr_us = 3000;
    if (!$value$plusargs("rd_us=%d", rd_us)) rd_us = 1000;
    if (!$value$plusargs("poll_us=%d", poll_us)) poll_us = 200;
    if (!$value$plusargs("first=%d", first)) first = 2;
    if (!$value$plusargs("count=%d", count)) count = 22;
    if (!$value$plusargs("settle_us=%d", settle_us)) settle_us = 12000;
    $display("card write %0d us, read %0d us; blocks %0d to %0d", wr_us, rd_us, first, first + count - 1);
    for (i = 0; i < 819200; i = i + 1) begin
        img[i] = $random;
        orig[i] = img[i];
        src[i] = $random;
    end
    for (i = 0; i < 1600; i = i + 1)
        written[i] = 0;
    // the buffer's stale contents on the FPGA: anything but X
    for (i = 0; i < 18432; i = i + 1)
        dut.track_buf[i] = 8'h5a;
    repeat (10) @(posedge clk);
    rst <= 0;
    img_mounted <= 1;
    @(posedge clk) img_mounted <= 0;
    @(posedge clk) enc_rst <= 0;
    maxgap = 0;
    if ($test$plusargs("from79"))
        track = 79;
    repeat (100000 * US / 1000) @(posedge clk);

    // 24 blocks a track: 0-11 side 0, 12-23 side 1
    for (b = first; b < first + count; b = b + 1) begin
        if (track != b / 24) begin
            track = b / 24;
            // step and settle
            repeat (settle_us * US) @(posedge clk);
        end
        side = b % 24 >= 12;
        s = b % 12;
        find(s, ok);
        if (!ok) begin
            $display("block %0d: address field not found (valid %h start %0d state %0d)", b, dut.buf_valid, dut.buf_start, dut.state);
            errors = errors + 1;
        end else begin
            @(posedge clk) wr_mode <= 1;
            put_field(b, s);
            written[b] = 1;
            @(posedge clk) wr_mode <= 0;
            $display("%0t block %0d written", $time, b);
        end
    end

    wait (dut.buf_dirty == 0 && !dut.copying && !dut.commit && !sd_ack && !sd_wr);
    repeat (100) @(posedge clk);
    lost = 0;
    for (b = first; b < first + count; b = b + 1) begin
        k = 0;
        for (i = 0; i < 512; i = i + 1)
            if (img[b * 512 + i] != src[b * 512 + i]) k = k + 1;
        if (k != 0) begin
            $display("block %0d: %0d bytes wrong on the card", b, k);
            lost = lost + 1;
        end
    end
    // a revolution more of reading
    repeat (200000 * US) @(posedge clk);
    $display("card: %0d writes, %0d reads, %0d blocks wrong; longest wait for a nibble %0d us", writes, reads, lost, maxgap / US);
    $display("fields read: %0d good, %0d with a spoiled checksum, %0d good with wrong data", rd_good, rd_bad, rd_wrong);
    if (rd_wrong != 0 || rd_good == 0) errors = errors + 1;
    if (maxgap > 500 * US) errors = errors + 1;
    if (errors == 0 && lost == 0) $display("PASS");
    else $display("FAIL");
    $finish;
end
endmodule
