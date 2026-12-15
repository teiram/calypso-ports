`timescale 1ns/1ps
// floppy_sd during a GCR format, as the ROM's .Sony driver does it: per side, a write of
// 1200 sync bytes and every sector (address field, data field of zeros), then a read
// that must find sector 0's address field next. The encoder only moves on with a fetch
// ack, as in floppy.v; the SD card holds its ack for the whole card write, as the
// calypso firmware does.
//   iverilog -g2012 -o tbf tb_floppy_format.sv ../rtl/floppy_sd.sv \
//       ../floppy_track_encoder.v && vvp tbf [+tracks=N] [+wr_us=N] [+rd_us=N] [+poll_us=N]
module tb;
reg clk = 0;
always #15.385 clk = ~clk;      // 32.5 MHz
localparam integer US = 33;     // clocks per microsecond, about

integer tracks, wr_us, rd_us, poll_us, settle_us;

reg [7:0] img [0:819199];
integer i, errors = 0;

// ---- encoder, paced like floppy.v: a byte every 16 us, once its fetch was acked ----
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

// ---- device ----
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
reg eject = 0;

floppy_sd #(.CLK_HZ(32_500_000)) dut(.clk(clk), .reset(rst), .img_mounted(img_mounted), .img_size(64'd819200),
    .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_lba(sd_lba), .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
    .insert(), .sides(), .mfm(), .hd(), .wp(), .eject(eject), .addr(enc_addr), .slot(slot),
    .ack(ack), .data(data), .bad(), .wr_mode(wr_mode), .wr_stb(wr_stb), .wr_byte(wr_byte),
    .mfm_wr_mode(1'b0), .mfm_wr_hold(), .mfm_wr_stb(1'b0), .mfm_wr_byte(8'd0), .mfm_wr_mark(1'b0), .mfm_wr_crc(1'b0));

// ---- SD card through the io controller ----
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

// ---- the Mac's side of a format ----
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

task sync_groups(input integer n);
    integer g;
    begin
        for (g = 0; g < n; g = g + 1) begin
            put(8'hff); put(8'h3f); put(8'hcf); put(8'hf3); put(8'hfc); put(8'hff);
        end
    end
endtask

integer after, spt, s, sec, k, gap, t0, nib, found, lost, stall, maxstall;
reg [23:0] hist;
initial begin
    if (!$value$plusargs("tracks=%d", tracks)) tracks = 3;
    if (!$value$plusargs("wr_us=%d", wr_us)) wr_us = 3000;
    if (!$value$plusargs("rd_us=%d", rd_us)) rd_us = 1000;
    if (!$value$plusargs("poll_us=%d", poll_us)) poll_us = 200;
    if (!$value$plusargs("settle_us=%d", settle_us)) settle_us = 12000;
    $display("card write %0d us, read %0d us, poll %0d us", wr_us, rd_us, poll_us);
    for (i = 0; i < 819200; i = i + 1)
        img[i] = 8'h55;
    repeat (10) @(posedge clk);
    rst <= 0;
    img_mounted <= 1;
    @(posedge clk) img_mounted <= 0;
    @(posedge clk) enc_rst <= 0;
    // the disk spins a while before the format starts
    repeat (200000 * US / 1000) @(posedge clk);
    gap = 8;

    for (track = 0; track < tracks; track = track + 1) begin
        spt = 12 - track / 16;
        if (track != 0) begin
            // step and settle
            repeat (settle_us * US) @(posedge clk);
        end
        for (s = 0; s < 2; s = s + 1) begin
            side = s;
            @(posedge clk) wr_mode <= 1;
            sync_groups(200);
            for (k = 0; k < spt; k = k + 1) begin
                // 2:1 interleave
                sec = k[0] ? (spt + 1) / 2 + k / 2 : k / 2;
                sync_groups(gap - 2);
                put(8'hd5); put(8'haa); put(8'h96);
                put(gcr(track[5:0])); put(gcr(sec)); put(gcr({s[0], 4'd0, track[6]}));
                put(gcr(6'h22)); put(gcr(track[5:0] ^ sec ^ {s[0], 4'd0, track[6]} ^ 6'h22));
                put(8'hde); put(8'haa);
                put(8'hff); put(8'h3f); put(8'hcf); put(8'hf3); put(8'hfc); put(8'hff);
                put(8'hd5); put(8'haa); put(8'had); put(gcr(sec));
                for (i = 0; i < 703; i = i + 1)
                    put(8'h96);
                put(8'hde); put(8'haa); put(8'hff); put(8'hff);
            end
            @(posedge clk) wr_mode <= 0;
            // swim.v: a long write restarts the encoder
            @(posedge clk) enc_rst <= 1;
            @(posedge clk) enc_rst <= 0;

            // the read: first nibble, then sector 0's address field within 1500 nibbles
            t0 = $time;
            stall = 0;
            maxstall = 0;
            nib = 0;
            found = -1;
            hist = 0;
            after = 0;
            while (found < 0 && nib < 1500) begin
                @(posedge clk);
                stall = stall + 1;
                if (rd_new) begin
                    if (stall > maxstall && nib > 0) maxstall = stall;
                    if (nib == 0) maxstall = stall;
                    stall = 0;
                    nib = nib + 1;
                    hist = {hist[15:0], rd_byte};
                    // the sector follows the track
                    if (after == 2) begin
                        found = 1;
                        for (i = 0; i < 64; i = i + 1)
                            if (gcr(i) == rd_byte) found = i + 100;
                    end
                    after = after == 0 ? 0 : after + 1;
                    if (hist[23:8] == 16'hd5aa && hist[7:0] == 8'h96)
                        after = 1;
                end
                if (stall > 32500 * 10) begin
                    nib = 9999;
                end
            end
            $display("t%0d s%0d: %0d nibbles, longest wait %0d us, %s", track, s, nib, maxstall / US,
                     found >= 100 ? (found == 100 ? "sector 0 next" : "WRONG sector next") :
                     "no address field");
            if (found != 100 || maxstall > 1500 * US) errors = errors + 1;
        end
    end

    // the formatted sectors must be zero, in the buffer and on the card
    wait (dut.buf_dirty == 0 && !dut.copying && !sd_ack && !sd_wr);
    repeat (100) @(posedge clk);
    lost = 0;
    for (track = 0; track < tracks; track = track + 1) begin
        spt = 12 - track / 16;
        for (s = 0; s < 2 * spt; s = s + 1) begin
            k = 0;
            for (i = 0; i < 512; i = i + 1)
                if (img[(track * 24 + s) * 512 + i] != 0) k = k + 1;
            if (k != 0) begin
                if (lost < 10) $display("track %0d block %0d: %0d bytes not zero", track, s, k);
                lost = lost + 1;
            end
        end
    end
    $display("card: %0d writes, %0d reads, %0d blocks not formatted", writes, reads, lost);
    if (errors == 0 && lost == 0) $display("PASS");
    else $display("FAIL");
    $finish;
end
endmodule
