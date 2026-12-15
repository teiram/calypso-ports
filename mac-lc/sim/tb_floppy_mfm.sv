`timescale 1ns/1ps
// MFM floppy writes through the whole chain: swim.v, floppy.v and floppy_sd.sv with a card
// model. The CPU side follows the LC ROM's .Sony driver: sector write $A6EFBE, format of a
// track side $A6F0DE, ID and data field reads $A6EE26/$A6EEE8.
// Build: verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb \
//       -DSIMULATION tb_floppy_mfm.sv ../swim.v ../floppy.v ../floppy_track_encoder.v \
//       ../MacLC_MiSTer/rtl/mfm_track_encoder.v ../rtl/floppy_sd.sv
//   [+dd] [+wr_us=N] [+rd_us=N] [+tracks=N] (tracks formatted, from +from=N) [+nosect] [+v]
module tb;
reg clk = 0;
always #15.385 clk = ~clk;      // 32.5 MHz
localparam integer US = 33;
reg [5:0] sc = 0;
always @(posedge clk) sc <= sc + 1;
wire cep = sc[1:0] == 0;
wire cen = sc[1:0] == 2;
wire slot = sc < 4;

integer wr_us, rd_us, tracks, from, spt, errors = 0;
reg dd;
reg [7:0] img [0:1474559];
reg [7:0] ref_img [0:1474559];
integer i;

// ---- SWIM ----
reg nreset = 0, sel = 0, rw = 1, uds = 1, head = 0;
reg [3:0] ra = 0;
reg [7:0] wd = 0;
wire [15:0] dout;
wire [21:0] daddr;
wire ack, bad, insert, sides, mfm, hd, wp, eject;
wire [7:0] ddata;
wire [1:0] ej;
wire im, is, mm, mh, ms, mk, mc;
wire [7:0] ib, mb;
swim swim(.clk(clk), .cep(cep), .cen(cen), ._reset(nreset), .selectSWIM(sel), ._cpuRW(rw), ._cpuUDS(uds),
    .dataIn({8'd0, wd}), .cpuAddrRegHi(ra), .SEL(head), .driveSel(1'b1), .dataOut(dout),
    .insertDisk({1'b0, insert}), .diskEject(ej), .diskSides({1'b0, sides}), .writeProtect({1'b1, wp}),
    .diskMFM({1'b0, mfm}), .diskHD({1'b0, hd}), .diskMotor(), .diskAct(),
    .iwmWriteMode(im), .iwmWriteStb(is), .iwmWriteByte(ib),
    .ismWriteMode(mm), .ismWriteHold(mh), .ismWriteStb(ms), .ismWriteByte(mb), .ismWriteMark(mk), .ismWriteCrc(mc),
    .dskReadAddrInt(daddr), .dskReadAckInt(ack), .dskReadAddrExt(), .dskReadAckExt(1'b0),
    .dskReadData(ddata), .dskReadBadInt(bad));

// ---- image ----
reg img_mounted = 0;
wire sd_rd, sd_wr;
reg sd_ack = 0;
wire [31:0] sd_lba;
reg [8:0] sd_buff_addr = 0;
reg [7:0] sd_buff_dout = 0;
wire [7:0] sd_buff_din;
reg sd_buff_wr = 0;
floppy_sd #(.CLK_HZ(32_500_000)) dut(.clk(clk), .reset(~nreset), .img_mounted(img_mounted),
    .img_size(dd ? 64'd737280 : 64'd1474560),
    .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_lba(sd_lba), .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
    .insert(insert), .sides(sides), .mfm(mfm), .hd(hd), .wp(wp), .eject(ej[0]), .addr(daddr), .slot(slot),
    .ack(ack), .data(ddata), .bad(bad), .wr_mode(im), .wr_stb(is), .wr_byte(ib),
    .mfm_wr_mode(mm), .mfm_wr_hold(mh), .mfm_wr_stb(ms), .mfm_wr_byte(mb), .mfm_wr_mark(mk), .mfm_wr_crc(mc));

integer writes = 0, reads = 0, holds = 0;
always @(posedge clk) if (mm && mh) holds <= holds + 1;
always @(posedge clk) begin : sd
    integer k, lba;
    if (sd_rd || sd_wr) begin
        lba = sd_lba;
        if (sd_wr) begin
            repeat (200 * US) @(posedge clk);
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

// ---- CPU accesses, ~1.2 us each ----
task wr(input [3:0] a, input [7:0] d);
    begin
        @(posedge clk);
        ra <= a; wd <= d; rw <= 0; sel <= 1; uds <= 0;
        repeat (12) @(posedge clk);
        sel <= 0; uds <= 1; rw <= 1;
        repeat (20) @(posedge clk);
    end
endtask
reg [7:0] q;
task rd(input [3:0] a);
    begin
        @(posedge clk);
        ra <= a; rw <= 1; sel <= 1; uds <= 0;
        repeat (12) @(posedge clk);
        q = dout[15:8];
        sel <= 0; uds <= 1;
        repeat (20) @(posedge clk);
    end
endtask
integer polls;
task space;     // tst.b (A4) / bpl, no limit in the ROM
    begin
        polls = 0;
        rd(7);
        while (!q[7]) begin
            rd(7);
            polls = polls + 1;
            if (polls > 4000000) begin $display("FAIL: handshake stuck"); $finish; end
        end
    end
endtask
task byt(input [7:0] d); begin space; wr(0, d); end endtask
task arm;
    begin rd(2); wr(6, 8'h18); wr(7, 8'h01); wr(6, 8'h01); rd(2); wr(7, 8'h08); end
endtask
task strobe(input [2:0] a, input h);    // drive register write
    begin
        head = h; repeat (40) @(posedge clk);
        wr(4, {5'h1e, a}); wr(4, {5'h1f, a}); wr(4, {5'h1e, a}); head = 0;
    end
endtask
integer cyl = 0;
task step(input out);       // out: towards track 0
    begin
        strobe({out, 2'b00}, 0); strobe(3'b001, 0);
        cyl = out ? cyl - 1 : cyl + 1;
        repeat (3000 * US) @(posedge clk);
        wr(4, 8'hf4);
    end
endtask
task seek(input integer t);
    begin
        while (cyl < t) step(0);
        while (cyl > t) step(1);
        repeat (5000 * US) @(posedge clk);
    end
endtask

// ---- ID field: $A6EE26 ----
reg [7:0] idc, idh, idr;
integer n, res;
task mbyte; begin rd(7); while (!q[7]) rd(7); rd(1); end endtask
task read_id;
    integer m;
    reg [7:0] hs;
    begin
        wr(4, 8'hf4);
        m = 0;
        while (m < 4) begin
            if (m == 0) arm;
            mbyte;
            if (q == (m < 3 ? 8'ha1 : 8'hfe)) m = m + 1; else m = 0;
        end
        mbyte; idc = q; mbyte; idh = q; mbyte; idr = q; mbyte; mbyte;
        rd(7); while (!q[7]) rd(7);
        hs = q; rd(1); rd(2); wr(6, 8'h18);
        res = (hs & 8'h22) ? -69 : 0;
    end
endtask
task find(input integer s, input integer r);
    integer g;
    begin
        head = s; g = 0; idr = 0; res = 0;
        while (res == 0 && idr != r) begin
            read_id;
            g = g + 1;
            if (g > 45) res = -81;
            if (idc != cyl || idh != s) res = -80;
        end
        if (res != 0) begin
            errors = errors + 1;
            $display("find t%0d s%0d r%0d: %0d (ID %0d %0d %0d)", cyl, s, r, res, idc, idh, idr);
        end
    end
endtask
// ---- data field: $A6EEE8 ----
reg [7:0] buffer [0:511];
task read_data;
    integer m;
    reg [7:0] hs;
    begin
        arm;
        res = 0;
        for (m = 0; m < 4 && res == 0; m = m + 1) begin
            mbyte;
            if (q != (m < 3 ? 8'ha1 : 8'hfb)) res = -71;
        end
        for (m = 0; m < 512 && res == 0; m = m + 1) begin mbyte; buffer[m] = q; end
        if (res == 0) begin
            mbyte; rd(7); while (!q[7]) rd(7);
            hs = q; rd(1); rd(2);
            if (hs & 8'h22) res = -72;
        end
        wr(6, 8'h18);
    end
endtask
function integer lba(input integer t, input integer s, input integer r);
    lba = (t * 2 + s) * spt + r - 1;
endfunction
task check_sector(input integer s, input integer r);
    integer a, w;
    begin
        find(s, r);
        read_data;
        a = lba(cyl, s, r) * 512; w = 0;
        for (n = 0; n < 512; n = n + 1) if (buffer[n] != ref_img[a + n]) w = w + 1;
        if (res != 0 || w != 0) begin
            errors = errors + 1;
            $display("read t%0d s%0d r%0d: result %0d, %0d bytes wrong", cyl, s, r, res, w);
        end
    end
endtask

// ---- sector write: $A6EFBE, with new random data ----
task write_sector(input integer s, input integer r);
    integer a;
    reg [7:0] hs;
    begin
        find(s, r);
        if ($test$plusargs("v")) $display("%0t us: write t%0d s%0d r%0d", $time / 1000000, cyl, s, r);
        a = lba(cyl, s, r) * 512;
        wr(4, 8'hf5); rd(2); wr(6, 8'h18); wr(7, 8'h10); wr(7, 8'h01); wr(6, 8'h01); rd(2);
        repeat (290 * US) @(posedge clk);
        wr(0, 0); wr(0, 0); wr(7, 8'h08);
        for (n = 0; n < 10; n = n + 1) byt(0);
        for (n = 0; n < 3; n = n + 1) begin space; wr(1, 8'ha1); end
        byt(8'hfb);
        for (n = 0; n < 512; n = n + 1) begin
            ref_img[a + n] = $urandom;
            byt(ref_img[a + n]);
        end
        space; wr(2, 8'hff);
        for (n = 0; n < 4; n = n + 1) byt(8'h4e);
        hs = q;
        wr(6, 8'h18);
        if (hs[5]) begin errors = errors + 1; $display("write t%0d s%0d r%0d: wrPerm/underrun -74", cyl, s, r); end
    end
endtask

// ---- format of one side: $A6F0DE ----
task format_side(input integer s);
    integer r, lim;
    reg [7:0] hs;
    begin
        head = s;
        wr(4, 8'hf4); rd(2); wr(6, 8'h18); wr(7, 8'h10); wr(7, 8'h01); wr(6, 8'h01);
        wr(0, 8'h4e); wr(0, 8'h4e); wr(7, 8'h08);
        lim = 'h34bc; space; wr(0, 8'h4e);
        while (q[3] && lim > 0) begin space; hs = q; wr(0, 8'h4e); q = hs; lim = lim - 1; end
        while (!q[3] && lim > 0) begin space; hs = q; wr(0, 8'h4e); q = hs; lim = lim - 1; end
        if (lim == 0) begin errors = errors + 1; $display("format t%0d s%0d: no index, -83", cyl, s); end
        wr(4, 8'hf5);
        for (n = 0; n < 79; n = n + 1) byt(8'h4e);
        for (n = 0; n < 12; n = n + 1) byt(0);
        for (n = 0; n < 3; n = n + 1) begin space; wr(1, 8'hc2); end
        byt(8'hfc);
        for (n = 0; n < 50; n = n + 1) byt(8'h4e);
        for (r = 1; r <= spt; r = r + 1) begin
            if (r != 1) for (n = 0; n < (dd ? 80 : 101); n = n + 1) byt(8'h4e);
            for (n = 0; n < 12; n = n + 1) byt(0);
            for (n = 0; n < 3; n = n + 1) begin space; wr(1, 8'ha1); end
            byt(8'hfe); byt(cyl); byt(s); byt(r); byt(2);
            space; wr(2, 8'hff);
            for (n = 0; n < 22; n = n + 1) byt(8'h4e);
            for (n = 0; n < 12; n = n + 1) byt(0);
            for (n = 0; n < 3; n = n + 1) begin space; wr(1, 8'ha1); end
            byt(8'hfb);
            for (n = 0; n < 512; n = n + 1) begin
                byt(8'hf6);
                ref_img[lba(cyl, s, r) * 512 + n] = 8'hf6;
            end
            space; wr(2, 8'hff);
        end
        n = 4; lim = s ? 1000 : 4; hs = 0;
        while (n >= 0 || (!hs[3] && lim > 0)) begin
            space; hs = q; wr(0, 8'h4e);
            n = n - 1; lim = lim - 1;
            if (n == 0) wr(4, 8'hf4);
        end
        if (s && lim <= 0) begin errors = errors + 1; $display("format t%0d s%0d: too long, -83", cyl, s); end
        if (hs[5]) begin errors = errors + 1; $display("format t%0d s%0d: error flag, -74", cyl, s); end
        wr(6, 8'h18);
    end
endtask

integer t, s, r, w;
initial begin
    dd = $test$plusargs("dd");
    if (!$value$plusargs("wr_us=%d", wr_us)) wr_us = 3000;
    if (!$value$plusargs("rd_us=%d", rd_us)) rd_us = 1000;
    if (!$value$plusargs("tracks=%d", tracks)) tracks = 2;
    if (!$value$plusargs("from=%d", from)) from = 0;
    spt = dd ? 9 : 18;
    for (i = 0; i < 1474560; i = i + 1) begin img[i] = $urandom; ref_img[i] = img[i]; end
    repeat (200) @(posedge clk);
    nreset = 1;
    repeat (200) @(posedge clk);
    img_mounted <= 1; @(posedge clk); img_mounted <= 0;
    repeat (2000) @(posedge clk);
    // IWM to ISM: $57 $17 $57 $57 to the mode register, then MFM and the motor on
    rd(4'hd); rd(4'hf);
    wr(4'hf, 8'h57); wr(4'hf, 8'h17); wr(4'hf, 8'h57); wr(4'hf, 8'h57);
    rd(6);
    if (!swim.ism_mode) begin $display("FAIL: no ISM mode"); $finish; end
    wr(5, 8'h00); wr(6, 8'h18); wr(7, 8'h82);
    repeat (2000 * US) @(posedge clk);

    // single sectors, next ones in a row, both sides, after a seek
    if (!$test$plusargs("nosect")) begin
        for (r = 3; r < 8; r = r + 1) write_sector(0, r);
        write_sector(1, 1); write_sector(1, spt); write_sector(0, spt);
        for (r = 2; r < 8; r = r + 1) check_sector(0, r);
        check_sector(1, 1); check_sector(1, 2); check_sector(1, spt); check_sector(0, spt);
        seek(3); write_sector(1, 4); write_sector(0, 9); seek(2); write_sector(0, 1); seek(3);
        check_sector(1, 4); check_sector(0, 9);
    end
    $display("sectors: %0d errors, card %0d writes %0d reads, disk held %0d us", errors, writes, reads, holds / 33);

    seek(from);
    for (t = from; t < from + tracks; t = t + 1) begin
        seek(t);
        format_side(0);
        format_side(1);
    end
    for (t = from + tracks - 1; t >= from; t = t - 1) begin
        seek(t);
        for (s = 0; s < 2; s = s + 1)
            for (r = 1; r <= spt; r = r + 1) check_sector(s, r);
    end
    seek(from); write_sector(1, 5); check_sector(1, 5);
    repeat (100000 * US) @(posedge clk);
    w = 0;
    for (i = 0; i < (dd ? 737280 : 1474560); i = i + 1)
        if (img[i] != ref_img[i]) begin
            if (w < 5) $display("image: byte %0d of block %0d is %h, not %h", i % 512, i / 512, img[i], ref_img[i]);
            w = w + 1;
        end
    $display("card: %0d writes, %0d reads; disk held %0d us; image: %0d bytes wrong", writes, reads, holds / 33, w);
    if (errors == 0 && w == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
    $finish;
end
endmodule
