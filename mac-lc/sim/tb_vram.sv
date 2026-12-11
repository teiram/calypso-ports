`timescale 1ps/1ps
// V8 video + vram_psram + psram.sv against the PSRAM model: random CPU writes at
// the 68020's fastest rate, then every displayed pixel against a shadow memory.
//   iverilog -g2012 -P tb_vram.MODE=3 -s tb_vram -o tb tb_vram.sv ../rtl/vram_psram.sv \
//       ../maclc_v8_video.sv ../../common/psram/psram.sv \
//       ../../common/psram/sim/{psram_model,altddio_out}.v && vvp -n tb
module tb_vram;
parameter integer MODE = 3;           // 0..3: 1, 2, 4, 8 bpp
parameter integer WR_CYCLE = 8;       // clk_sys clocks per CPU bus cycle
parameter real TOUT = 1200.0, TIN = 600.0, TACLK = 3500.0, TKOH = 1600.0;

reg clk = 0, clk_vid = 0, clk_sys = 0;
always #(4960) clk = ~clk;            // 100.8 MHz
always #(19840) clk_vid = ~clk_vid; // 25.2 MHz
always #(15384.6) clk_sys = ~clk_sys; // 32.5 MHz

wire [3:0] sio_f, sio_c;
wire ce_f, pclk_f, ce_c, pclk_c;
assign #(TOUT) ce_c = ce_f;
assign #(TOUT) pclk_c = pclk_f;
genvar gi;
generate for (gi = 0; gi < 4; gi = gi + 1) begin : b
    assign #(TOUT) sio_c[gi] = fb.psram.sio_oe[gi] ? fb.psram.sio_o[gi] : 1'bz;
    assign #(TIN)  sio_f[gi] = chip.oe && chip.o[gi] !== 1'bx ? chip.o[gi] :
                               fb.psram.sio_oe[gi] ? fb.psram.sio_o[gi] : 1'b1;
end endgenerate
psram_model #(.TACLK(TACLK), .TKOH(TKOH)) chip(.clk(pclk_c), .ce_n(ce_c), .sio(sio_c));

reg init = 1, rst = 1;
reg wr = 0; reg [17:0] wa; reg [15:0] wd; reg [1:0] wb; wire hold;
wire line_t, line_buf; wire [17:0] line_base; wire [9:0] line_words, lb_addr; wire [15:0] lb_q;
wire hs, vs, hb, vb, de; wire [7:0] r, g, bl, pa; reg [23:0] pd;
wire [10:0] wpl;
always @(posedge clk_vid) pd <= {pa, ~pa, pa};

vram_psram #(.MHZ(101)) fb(.clk(clk), .init(init), .wr_clk(clk_sys), .wr(wr), .wr_addr(wa),
    .wr_data(wd), .wr_be(wb), .wr_hold(hold), .vid_clk(clk_vid), .line_t(line_t),
    .line_buf(line_buf), .line_base(line_base), .line_words(line_words), .rd_addr(lb_addr),
    .rd_data(lb_q), .PSRAM_CLK(pclk_f), .PSRAM_SIO(sio_f), .PSRAM_CE(ce_f));
maclc_v8_video v8(.clk_sys(clk_vid), .clk8_en_p(1'b0), .pix_ce(1'b1), .reset(rst),
    .video_mode(MODE[2:0]), .monitor_id(4'h6), .test_bypass_vram(1'b0), .test_pattern_sel(2'd0),
    .hsync(hs), .vsync(vs), .hblank(hb), .vblank(vb), .vga_r(r), .vga_g(g), .vga_b(bl), .de(de),
    .ce_pix(), .palette_addr(pa), .palette_data(pd), .words_per_line(wpl), .line_t(line_t),
    .line_buf(line_buf), .line_base(line_base), .line_words(line_words),
    .linebuf_addr(lb_addr), .linebuf_q(lb_q));

localparam integer BPP = 1 << MODE;
localparam integer WPL = 640 * BPP / 16;
localparam integer WORDS = WPL * 480;
reg [15:0] shadow [0:262143];
integer i, n, pix_err = 0, pix_n = 0, mem_err = 0, late = 0, holds = 0, pushes = 0;

// CE# low time and 1 KB page crossing
realtime t_low = 0, ce_max = 0;
integer crossed = 0;
always @(negedge ce_c) t_low = $realtime;
always @(posedge ce_c) if ($realtime - t_low > ce_max) ce_max = $realtime - t_low;
always @(posedge clk) if (fb.ram_rd && {1'b0, fb.ram_addr[8:0]} + fb.len > 512) crossed = crossed + 1;

// a line must be complete when the next request arrives
always @(posedge clk) if (!rst && fb.ram_ready && fb.line_ts[2] != fb.line_ts[1])
    if (fb.left != 0 || (fb.is_read && fb.state != 0)) late = late + 1;

task cpu_write(input [17:0] a, input [15:0] d, input [1:0] be);
    begin
        while (hold) begin holds = holds + 1; @(posedge clk_sys); #1; end
        wr = 1; wa = a; wd = d; wb = be;
        if (be[0]) shadow[a][7:0] = d[7:0];
        if (be[1]) shadow[a][15:8] = d[15:8];
        @(posedge clk_sys); #1; wr = 0; pushes = pushes + 1;
        repeat (WR_CYCLE - 1) @(posedge clk_sys);
        #1;
    end
endtask

reg busy = 0;
always begin
    wait (busy);
    @(negedge vb); @(posedge vb);
    busy = 0;
end

// pixel checker, from the sync outputs only
reg chk = 0, de_d = 0, vb_d = 0;
integer x = 0, y = 0, w;
reg [7:0] e;
always @(posedge clk_vid) begin
    #100;
    if (vb) begin y = 0; x = 0; end
    if (de) begin
        if (chk) begin
            w = shadow[y * WPL + x * BPP / 16];
            e = (w >> (16 - BPP - (x * BPP) % 16)) & ((1 << BPP) - 1);
            e = (e << (8 - BPP)) | ((1 << (8 - BPP)) - 1);
            pix_n = pix_n + 1;
            if (r !== e) begin
                pix_err = pix_err + 1;
                if (pix_err < 6) $display("pixel %0d,%0d: got %h expected %h", x, y, r, e);
            end
        end
        x = x + 1;
    end else if (de_d) begin
        if (chk && x != 640) $display("line %0d has %0d pixels", y, x);
        x = 0; y = y + 1;
    end
    de_d = de;
end

initial begin
    for (i = 0; i < 262144; i = i + 1) shadow[i] = 16'h0000;
    for (i = 0; i < 524288; i = i + 1) chip.mem[i] = 8'h00;
    repeat (20) @(posedge clk_sys);
    init = 0;
    wait (fb.ram_ready);
    @(posedge clk_vid) rst = 0;
    @(posedge clk_sys); #1;
    // sequential word fill as fast as possible, then random words and bytes
    for (i = 0; i < WORDS; i = i + 1) cpu_write(i, $random, 2'b11);
    for (i = 0; i < 20000; i = i + 1) begin
        n = 1 + $urandom % 3;
        cpu_write($urandom % WORDS, $random, n[1:0]);
    end
    repeat (20000) @(posedge clk_sys);
    for (i = 0; i < WORDS; i = i + 1)
        if (({chip.mem[2 * i + 1], chip.mem[2 * i]} ^ fb.key_rom[i[7:0]] ^ fb.row_key(i[17:0])) !== shadow[i]) mem_err = mem_err + 1;
    // the second frame is checked under writes that don't change the contents
    @(posedge vb); chk = 1;
    @(negedge vb); @(posedge vb);
    busy = 1;
    while (busy) begin
        n = $urandom % WORDS;
        for (i = 0; i < 32 && n + i < WORDS; i = i + 1) cpu_write(n + i, shadow[n + i], 1 + $urandom % 3);
        repeat ($urandom % 400) @(posedge clk_sys);
        #1;
    end
    chk = 0;
    $display("mode %0d cycle %0d: pushes %0d hold clocks %0d | mem errors %0d, pixels %0d errors %0d, late lines %0d, page crossings %0d, CE# low max %0.2f us, chip errors %0d %s",
        MODE, WR_CYCLE, pushes, holds, mem_err, pix_n, pix_err, late, crossed, ce_max / 1e6, chip.errs,
        mem_err + pix_err + late + crossed + chip.errs == 0 && pix_n == 614400 ? "PASS" : "FAIL");
    $finish;
end
endmodule
