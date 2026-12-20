// The core with lynx_ram and the SDRAM against the original with a memory for each bank
`timescale 1ps/1ps
module tb;
    reg clk96 = 0; reg clk48 = 0; reg sclk = 0;
    always begin sclk = 1; #2000 clk96 = 1; clk48 = !clk48; #3208 sclk = 0; #2000 clk96 = 0; #3209; end
    reg [4:0] ce = 0; always @(posedge clk48) ce <= ce + 1;
    reg init = 1; reg go = 0; wire ready; reg load_wr = 0; reg [14:0] la = 0; reg [7:0] rom[32768];
    wire [15:0] dq; wire [11:0] A; wire dml, dmh, ncs, nwe, nras, ncas, cke; wire [1:0] ba; int errors, bad = 0, badv = 0, cyc = 0, writes2 = 0, frames = 0;
    string romf, out; int ms, shot;
    wire reset = go;
    wire [3:0] row; reg [7:0] col = 8'hff; reg [7:0] keys[16];
    always @* col = keys[row];
    // new
    wire [15:0] a0, a1, a22, a4; wire [7:0] d1; wire r0, r1, r2, w1, w2, r4, w4, r, g, b, hs, vs, bl; wire [13:0] va; wire [31:0] vq; wire [7:0] q; wire rfsh;
    lynx dut(.clock(clk48), .pe12M(ce[1:0]==1), .ne6M0(ce[2:0]==7), .pe6M0(ce[2:0]==3), .pe1M5(ce==15), .reset(reset), .rfsh(rfsh), .r(r), .g(g), .b(b), .blank(bl), .hsync(hs), .vsync(vs), .sound(), .row(row), .col(col), .\break (1'b1), .joy0(8'hff), .joy1(8'hff),
        .mem0A(a0), .mem0Q(q), .mem0R(r0), .mem1A(a1), .mem1D(d1), .mem1Q(q), .mem1R(r1), .mem1W(w1), .mem2A1(va), .mem2Q1(vq), .mem2A2(a22), .mem2D2(), .mem2Q2(q), .mem2R2(r2), .mem2W2(w2), .mem4A(a4), .mem4D(), .mem4Q(q), .mem4R(r4), .mem4W(w4), .tape(1'b0), .motor(), .fdcA(), .fdcD(), .fdcQ(8'h80), .fdcR(), .fdcW(), .fdcSel(), .fdcSide());
    lynx_ram ram(.SDRAM_DQ(dq), .SDRAM_A(A), .SDRAM_DQML(dml), .SDRAM_DQMH(dmh), .SDRAM_BA(ba), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CKE(cke), .init(init), .clk(clk96), .ce(ce), .ready(ready),
        .cpu_addr(a1), .cpu_din(d1), .rom_rd(r0), .rom_page(a0[15:13] == 3'd7 ? 2'd3 : a0[14:13]), .bank_rd({r4, r2, r1}), .bank_wr({w4, w2, w1}), .cpu_dout(q), .video_addr(va), .video_dout(vq), .load_wr(load_wr), .load_addr(la), .load_data(rom[la]));
    sdram_model chip(.clk(sclk), .cke(cke), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe), .ba(ba), .a(A), .dqm({dmh, dml}), .dq(dq), .dq_driven(|ram.dq_oe), .errors(errors));
    // reference
    wire [15:0] ra0, ra1, ra22, ra4, rva; wire [7:0] rd1, rd2, rd4; wire rr0, rr1, rw1, rw2, rr4, rw4, R, G, B, HS, VS; reg [7:0] q0, q1, q2, q4, vq1; wire [3:0] rrow;
    reg [7:0] m1[65536], m2[65536], m4[65536];
    always @(posedge clk48) begin q0 <= rom[{ra0[15:13] == 3'd7 ? 2'd3 : ra0[14:13], ra0[12:0]}]; q1 <= m1[ra1]; q2 <= m2[ra22]; q4 <= m4[ra4]; vq1 <= m2[rva]; if (rw1) m1[ra1] <= rd1; if (rw2) m2[ra22] <= rd2; if (rw4) m4[ra4] <= rd4; end
    lynx_ref refc(.clock(clk48), .pe12M(ce[1:0]==1), .ne6M0(ce[2:0]==7), .pe6M0(ce[2:0]==3), .pe1M5(ce==15), .reset(reset), .rfsh(), .r(R), .g(G), .b(B), .blank(), .hsync(HS), .vsync(VS), .sound(), .row(rrow), .col(keys[rrow]), .\break (1'b1), .joy0(8'hff), .joy1(8'hff),
        .mem0A(ra0), .mem0Q(q0), .mem0R(rr0), .mem1A(ra1), .mem1D(rd1), .mem1Q(q1), .mem1R(rr1), .mem1W(rw1), .mem2A1(rva), .mem2Q1(vq1), .mem2A2(ra22), .mem2D2(rd2), .mem2Q2(q2), .mem2W2(rw2), .mem4A(ra4), .mem4D(rd4), .mem4Q(q4), .mem4R(rr4), .mem4W(rw4), .tape(1'b0), .motor(), .fdcA(), .fdcD(), .fdcQ(8'h80), .fdcR(), .fdcW(), .fdcSel(), .fdcSide());

    reg [4:0] dl[32]; integer f = 0, px = 0; reg vsl = 0, hsl = 0; reg wl = 0; int ln = 0, pxl = 0; byte unsigned pic[320][800];
    always @(posedge clk48) begin
        for (int i = 31; i > 0; i--) dl[i] <= dl[i-1]; dl[0] <= {R, G, B, HS, VS};
        if (go) begin
            cyc <= cyc + 1;
            if (a1 !== ra1 || ((w1 | w2 | w4) && d1 !== rd1) || {r1, w1, w2, r4, w4, r0} !== {rr1, rw1, rw2, rr4, rw4, rr0}) begin bad++; if (bad < 6) $display("%0d CPU a %04x %04x data %02x %02x rd/wr %b %b reg82 %02x", cyc, a1, ra1, d1, rd1, {r4, w4, r2, w2, r1, w1, r0}, {rr4, rw4, 1'b0, rw2, rr1, rw1, rr0}, dut.reg82); end
            if (cyc > 5000 && {r, g, b, hs, vs} !== dl[31]) begin badv++; if (badv < 6) $display("%0d video %b ref %b", cyc, {r, g, b, hs, vs}, dl[31]); end
            wl <= w1 | w2 | w4; if (!wl && (w1 + w2 + w4) > 1) writes2++;
            if ((|ram.pend) && ram.cpu_rd && ram.slot_cpu) begin bad++; if (bad < 20) $display("%0d read with writes left", cyc); end
            if (ce[1:0] == 1) begin
                hsl <= hs; vsl <= vs;
                if (hs && !hsl) begin pxl = 0; ln = ln + 1; end else pxl = pxl + 1;
                if (vs && !vsl) begin frames++; ln = 0; end
                if (ln < 320 && pxl < 800) pic[ln][pxl] = {5'd0, r, g, b};
            end
        end
    end
    task save(string n); int h; h = $fopen(n, "wb"); $fwrite(h, "P6\n760 312\n255\n"); for (int y = 0; y < 312; y++) for (int x = 0; x < 760; x++) $fwrite(h, "%c%c%c", pic[y][x][2] ? 8'd255 : 8'd16, pic[y][x][1] ? 8'd255 : 8'd16, pic[y][x][0] ? 8'd255 : 8'd16); $fclose(h); endtask
    task key(int r, int c); keys[r][c] = 0; #60ms; keys[r][c] = 1; #60ms; endtask
    initial begin
        for (int i = 0; i < 16; i++) keys[i] = 8'hff;
        for (int i = 0; i < 65536; i++) begin m1[i] = i; m2[i] = i; m4[i] = i; end
        for (int i = 0; i < 65536; i++) begin   // the same start in both
            chip.mem[{2'd1, 3'd0, 2'd1, i[15:1]}][8*i[0] +: 8] = i[7:0]; chip.mem[{2'd1, 3'd0, 2'd2, i[15:1]}][8*i[0] +: 8] = i[7:0];
            chip.mem[{2'd0, 5'd0, i[13:0], i[15]}][8*i[14] +: 8] = i[7:0]; end
        if (!$value$plusargs("rom=%s", romf)) romf = "lynx128.rom"; if (!$value$plusargs("ms=%d", ms)) ms = 20; if (!$value$plusargs("out=%s", out)) out = "shot.ppm";
        f = $fopen(romf, "rb"); void'($fread(rom, f)); $fclose(f);
        #1000000 init = 0; wait (ready);
        for (int i = 0; i < 32768; i++) begin @(posedge clk48); la <= i; load_wr <= 1; @(posedge clk48); load_wr <= 0; repeat (18) @(posedge clk48); end
        repeat (40) @(posedge clk48); while (ce != 5) @(posedge clk48); go <= 1;
        for (int i = 1; i <= ms; i++) begin
            #1ms; if (i % 100 == 0) begin $display("%0d ms: CPU %0d video %0d SDRAM %0d differences, %0d writes to more than one bank, refresh at most each %0d ns, a=%04x", i, bad, badv, errors, writes2, chip.max_ref/1000, a1); save(out); $fflush(); end
            if (bad + badv + errors > 2000) break; end
        $display("END %0d ms: CPU %0d video %0d SDRAM %0d, %0d frames, %0d writes to more than one bank, refresh %0d ns", cyc/48000, bad, badv, errors, frames, writes2, chip.max_ref/1000); save(out); $finish;
    end
endmodule
