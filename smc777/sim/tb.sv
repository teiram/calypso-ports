// The machine with the memory, the picture and a model of the SDRAM, for Verilator
// The processor only gets the clocks when it advances: the same, and much faster to simulate
module T80s(input RESET_n, input CLK, input CEN, input WAIT_n, input INT_n, input NMI_n, input BUSRQ_n, input OUT0, input [7:0] DI,
    output M1_n, output MREQ_n, output IORQ_n, output RD_n, output WR_n, output RFSH_n, output HALT_n, output BUSAK_n, output [15:0] A, output [7:0] DO);
    T80s_core core(.CLK(tb.cpu_clk), .CEN(1'b1), .*);
endmodule

module tb(
    input cpu_clk, input clk, input clk_pixel, input reset, input init,
    input load_wr, input [17:0] load_addr, input [7:0] load_din,
    input [10:0] ps2_key, input [5:0] joy0,
    input [1:0] img_mounted, input [63:0] img_size, output [31:0] sd_lba, output [1:0] sd_rd, output [1:0] sd_wr, input sd_ack,
    input [8:0] sd_buff_addr, input [7:0] sd_buff_dout, output [7:0] sd_buff_din, input sd_buff_wr,
    input fast, output hs, output vs, output hb, output vb, output [3:0] r, output [3:0] g, output [3:0] b,
    output [15:0] pc, output m1_n, output cpu_ce, output io_wr, output io_rd, output [15:0] io_port, output [7:0] io_data, output [15:0] audio);
    wire rd, wr, rom, kr; wire [15:0] ma; wire [7:0] di, dq; wire [17:0] ka;
    wire ce, hbl, vbl; wire [7:0] R, G, B;
    smc777 #(.CLK_MUL(1)) m(.clk_sys(clk), .reset(reset), .reset_warm(1'b0), .border_en(1'b0), .smc70_il(1'b0), .ps2_key(ps2_key), .joy0(joy0), .joy1(6'd0), .mouse_en(1'b0), .ps2_mouse(25'd0),
        .mem_rd(rd), .mem_wr(wr), .mem_rom(rom), .mem_addr(ma), .mem_din(di), .mem_dout(dq), .kanji_rd(kr), .kanji_addr(ka),
        .ce_pix(ce), .R(R), .G(G), .B(B), .HSync(), .VSync(), .HBlank(hbl), .VBlank(vbl), .audio_l(audio), .audio_r(),
        .tape_in(1'b0), .tape_motor(), .tape_out(), .cpu_turbo(1'b0), .tape_audio(1'b0), .fdd_fast(fast),
        .img_mounted(img_mounted), .img_size(img_size), .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
        .fdd_busy(), .caps_led(), .kana_led(), .cpu_addr(pc), .cpu_ce(cpu_ce), .cpu_m1_n(m1_n), .dbg_io_wr(io_wr), .dbg_io_rd(io_rd), .dbg_io_port(io_port), .dbg_io_data(io_data));
    wire [12:0] a; wire [15:0] d; wire ml, mh, cs, ras, cas, we, cke; wire [1:0] ba;
    memory mem(.clk(clk), .init(init), .rd(rd), .wr(wr), .rom(rom), .addr(ma), .din(di), .dout(dq), .kanji_rd(kr), .kanji_addr(ka), .load_wr(load_wr), .load_addr(load_addr), .load_din(load_din),
        .SDRAM_A(a), .SDRAM_DQ(d), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_nCS(cs), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_nWE(we), .SDRAM_BA(ba), .SDRAM_CKE(cke));
    // CAS latency 2
    reg [15:0] chip[1<<18]; reg [11:0] row; reg open = 0; reg [15:0] q1, q2; reg v1 = 0, v2 = 0; integer busy = 0, last = 0, now = 0;
    assign d = v2 ? q2 : 16'hzzzz;
    always @(posedge clk) begin
        now <= now + 1; v1 <= 0; v2 <= v1; q2 <= q1; if (busy != 0) busy <= busy - 1;
        case ({ras, cas, we})
            3'b011: begin if (open || busy != 0) $display("SDRAM: ACTIVE too early"); row <= a[11:0]; open <= 1; end
            3'b101: begin if (!open) $display("SDRAM: READ without row"); q1 <= chip[{row[9:0], a[7:0]}]; v1 <= 1; open <= 0; busy <= 3; end
            3'b100: begin if (!open) $display("SDRAM: WRITE without row"); if (!ml) chip[{row[9:0], a[7:0]}][7:0] <= d[7:0]; if (!mh) chip[{row[9:0], a[7:0]}][15:8] <= d[15:8]; open <= 0; busy <= 3; end
            3'b001: begin if (open || busy != 0) $display("SDRAM: REFRESH too early"); if (now - last > 500 && now > 10000) $display("SDRAM: %0d clocks without refresh", now - last); last <= now; busy <= 2; end
            default: ;
        endcase
    end
    vga_lines v(.clk(clk), .ce(ce), .hblank(hbl), .vblank(vbl), .color({R[7:4], G[7:4], B[7:4]}), .clk_pixel(clk_pixel), .tv(1'b0), .scanlines(2'd0), .hs(hs), .vs(vs), .hb(hb), .vb(vb), .r(r), .g(g), .b(b));
endmodule
