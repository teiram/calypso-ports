`timescale 1ps/1ps
// sdram_rotate with the scandoubler, against an ideal memory with the same picture, and the sprite
// reads with the timing of the board: address at 100 ns of each period of 8 pixels, loads at 500 and
// 1300 ns, and a last period of 6 pixels in each line.
module tb;
parameter integer ROT = 2, FILT = 1, FRAMES = 4, BREAK = 0, DUMP = 0, H = 40;
localparam integer W = 255, HT = 318, VT = H + 16, X0 = 5;
reg clk = 0;
always #6250 clk = ~clk;
reg clk_sd = 0;
initial begin #18750; forever begin clk_sd = 1; #6250 clk_sd = 0; #6250; end end    // PLL phase 10 ns, pad 2.5 ns

// picture, as the top hands it over
integer t = 0;
integer px;
integer py;
integer f = 0;
reg run = 0;
reg hb = 1;
reg vb = 1;
reg hs = 1;
reg vs = 1;
reg [3:0] r = 0;
reg [3:0] g = 0;
reg [3:0] b = 0;
reg [31:0] h;
reg hb_q = 1;
reg vb_q = 1;
reg vs_q = 1;
reg [11:0] c_q = 0;
reg [4:0] hs_q = 5'h1f;
always @(posedge clk) begin
    {hb_q, vb_q, vs_q, c_q} <= {hb, vb, vs, hb | vb ? 12'd0 : {r, g, b}};
    hs_q <= {hs_q[3:0], hs};
    if (run) begin
        if (t % 16 == 0) begin
            px = (t / 16) % HT; py = (t / 16 / HT) % VT; f = (t / 16 / HT) / VT;
            hb <= !(px >= X0 && px < W); vb <= !(py < H);
            hs <= !(px >= 283 && px < 303); vs <= !(py == H + 1);
            h = (px * 32'd73856093) ^ (py * 32'd19349663) ^ (f * 32'd83492791);
            h = h ^ (h >> 13); h = h * 32'd1274126177;
            if (DUMP) {r, g, b} <= {py < H / 2 ? 4'hf : 4'h3, px < 125 ? 4'hf : 4'h0, (px / 8 + py / 8) % 2 ? 4'hf : 4'h0};
            else {r, g, b} <= h[27:16];
        end
        t <= t + 1;
    end
end

wire [1:0] ireq, oreq, iack, oack;
wire [1:0] ifr[2], ofr[2];
wire [10:0] irow[2], icol[2], orow[2], ocol[2];
wire [15:0] id[2], od[2];
wire [7:0] ro[2], go[2], bo[2];
wire hbo[2], vbo[2];
integer j;
genvar i;
generate for (i = 0; i < 2; i = i + 1) begin: u
    scandoubler #(.HCNT_WIDTH(9), .COLOR_DEPTH(4), .HSCNT_WIDTH(12), .OUT_COLOR_DEPTH(8)) sd(
        .clk_sys(clk), .bypass(1'b0), .rotateonly(1'b0), .ce_divider(4'd15),
        .pixel_ena_x1(), .pixel_ena_x2(), .pixel_ena(), .scanlines(2'd0),
        .rotation(ROT[1:0]), .hfilter(FILT[0]), .vfilter(FILT[0]),
        .hb_in(hb_q), .vb_in(vb_q), .hs_in(hs_q[4]), .vs_in(vs_q), .r_in(c_q[11:8]), .g_in(c_q[7:4]), .b_in(c_q[3:0]),
        .hb_out(hbo[i]), .vb_out(vbo[i]), .hs_out(), .vs_out(), .r_out(ro[i]), .g_out(go[i]), .b_out(bo[i]),
        .vidin_req(ireq[i]), .vidin_frame(ifr[i]), .vidin_row(irow[i]), .vidin_col(icol[i]), .vidin_d(id[i]), .vidin_ack(iack[i]),
        .vidout_req(oreq[i]), .vidout_frame(ofr[i]), .vidout_row(orow[i]), .vidout_col(ocol[i]), .vidout_d(od[i]), .vidout_ack(oack[i]));
    initial begin
        sd.framing.line_toggle = 0; sd.rotate.fetch = 0; sd.rotate.vidin_req = 0; sd.rotate.rowwptr = 0;
        for (j = 0; j < 512; j = j + 1) begin sd.rotate.linebuffer1[j] = 0; sd.rotate.linebuffer2[j] = 0; end
    end
end endgenerate

// ideal memory: 8 acks, the pixel one clock later; a word every 4 clocks
reg [15:0] m[0:(1<<20)-1];
initial for (j = 0; j < (1<<20); j = j + 1) m[j] = 0;
reg a = 0;
reg ad = 0;
reg [3:0] c = 0;
reg oa = 0;
reg [15:0] oq;
reg [1:0] oc = 0;
reg [3:0] ow = 0;
assign iack[0] = a;
assign oack[0] = oa;
assign od[0] = oq;
always @(posedge clk) begin
    ad <= a;
    if (c != 0) begin c <= c - 1; if (c == 5) a <= 0; end else if (ireq[0]) begin c <= 12; a <= 1; end
    if (ad) m[{ifr[0][0], icol[0][9:0], irow[0][8:0]}] <= id[0];
    oa <= 0; oc <= oc + 1;
    if (oc == 0 && (ow != 0 || oreq[0])) begin
        oa <= 1; oq <= m[{ofr[0][0], orow[0][9:0], ocol[0][8:0]}]; ow <= ow != 0 ? ow - 1 : 7;
    end
end

// download: a byte each 330 ns, one of each 61 of the 64 KB (the others are already there)
reg [7:0] rom[0:65535];
reg dl_req = 0;
reg [16:0] da;
reg [14:0] dl_addr;
reg [1:0] dl_ds;
reg [7:0] dl_data;
// sprites
reg rom_load_r = 0;
reg [12:0] k_r = 0;
reg half_r = 0;
wire #3000 rom_load = rom_load_r;
wire [12:0] #5000 k = k_r;
wire #5000 half = half_r;
wire [63:0] rom_dout;
wire [31:0] rd32 = half ? rom_dout[63:32] : rom_dout[31:0];
integer rc = 0;
integer rbad = 0;
integer margin = 999999;
integer pos;
time t_chg;
always @(rom_dout) t_chg = $time;
task chk;
    begin
        rc = rc + 1;
        if (rd32 !== {rom[{2'd3, k, half}], rom[{2'd2, k, half}], rom[{2'd1, k, half}], rom[{2'd0, k, half}]}) begin
            rbad = rbad + 1; if (rbad < 5) $display("sprite %h %b: %h", k, half, rd32);
        end
        if (!half && $time - t_chg < margin) margin = $time - t_chg;
    end
endtask
always @(posedge clk) if (run) begin
    pos = (t / 16) % HT;                      // 0..317, J16 = pos % 8, latch at 1
    if (pos % 8 == 1 && t % 16 == 8) begin rom_load_r <= 1; k_r <= $random; end
    if (pos % 8 == 1 && t % 16 == 12) half_r <= 0;
    if (pos % 8 == 2 && t % 16 == 0) rom_load_r <= 0;
    if (pos % 8 == 3 && t % 16 == 8 && f > 0) chk;
    if (pos % 8 == 5 && t % 16 == 12) half_r <= 1;
    if (pos % 8 == 7 && t % 16 == 8 && f > 0) chk;
end
// the second load of the last period (pos 315 + 4 -> 1 of the next line) goes with the next latch
// and its data is held: checked by the clocks from the latch, below
integer since = 99;
integer hold_min = 999;
reg [63:0] rd_d;
always @(posedge clk) begin
    rd_d <= rom_dout;
    if (rom_load && since > 40) since <= 0; else since <= since + 1;
    if (run && f > 0 && rom_dout !== rd_d && since < hold_min) hold_min = since;
end

wire [15:0] dq;
wire [11:0] sa;
wire [1:0] sdqm, sba;
wire cs, ras, cas, we;
reg init = 1;
sdram_rotate dut(.clk(clk), .init(init), .SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(sdqm[0]), .SDRAM_DQMH(sdqm[1]),
    .SDRAM_BA(sba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas),
    .dl_req(dl_req), .dl_addr(dl_addr), .dl_ds(dl_ds), .dl_data(dl_data),
    .rom_load(rom_load), .rom_addr(k), .rom_dout(rom_dout),
    .vidin_req(ireq[1]), .vidin_frame(ifr[1][0]), .vidin_row(irow[1][9:0]), .vidin_col(icol[1][9:0]), .vidin_d(id[1]), .vidin_ack(iack[1]),
    .vidout_req(oreq[1]), .vidout_frame(ofr[1][0]), .vidout_row(orow[1][9:0]), .vidout_col(ocol[1][9:0]), .vidout_d(od[1]), .vidout_ack(oack[1]));
wire #2500 cs_d = cs;
wire #2500 ras_d = ras;
wire #2500 cas_d = cas;
wire #2500 we_d = we;
wire [11:0] #2500 a_d = sa;
wire [1:0] #2500 ba_d = sba;
wire [1:0] #2500 dqm_d = sdqm;
wire [15:0] dq_c;
assign #2500 dq_c = dut.dq_oe ? dut.dq_out : 16'bz;
assign #1500 dq = chip.q[16] ? chip.q[15:0] : 16'bz;
sdram_model chip(.clk(clk_sd), .dq(dq_c), .a(a_d), .dqm(dqm_d), .ba(ba_d), .cs_n(cs_d), .ras_n(ras_d), .cas_n(cas_d), .we_n(we_d));
initial for (j = 0; j < (1<<20); j = j + 1) begin chip.mem[(2<<20)+j] = 0; chip.mem[(3<<20)+j] = 0; end

// VGA lines of the sync and from it to the picture
integer vsl = 0;
integer bp = 0;
integer vsl_q = 0;
integer bp_q = 0;
reg hs_d = 1;
reg vb_d = 1;
always @(posedge clk) begin
    hs_d <= u[1].sd.hs_out; vb_d <= vbo[1];
    if (vb_d && !vbo[1]) begin vsl_q = vsl; bp_q = bp; end
    if (!vbo[1]) begin vsl = 0; bp = 0; end
    else if (hs_d && !u[1].sd.hs_out) begin if (!u[1].sd.vs_out) vsl = vsl + 1; else if (vsl > 0) bp = bp + 1; end
end
integer cmp = 0;
integer bad = 0;
integer lit = 0;
integer fd;
reg [1:0] half_px = 0;
always @(posedge clk) if (run) begin
    if (f >= 3 && !hbo[0] && !vbo[0]) begin
        cmp = cmp + 1;
        if ({ro[0], go[0], bo[0]} != 0) lit = lit + 1;
        if ({ro[0], go[0], bo[0]} !== {ro[1], go[1], bo[1]}) begin
            bad = bad + 1; if (bad < 4) $display("diff f%0d x%0d y%0d %h %h", f, px, py, {ro[0], go[0], bo[0]}, {ro[1], go[1], bo[1]});
        end
        half_px = half_px + 1;
        if (DUMP && f == 3 && half_px == 0) $fwrite(fd, "%0d %0d %0d\n", ro[1], go[1], bo[1]);
    end
    if (BREAK && f == 3 && py == 20) force dut.sd_din = 16'h1234; else if (BREAK) release dut.sd_din;
end
initial begin
    if (DUMP) fd = $fopen("/tmp/qbert_dump.txt", "w");
    for (j = 0; j < 65536; j = j + 1) rom[j] = $random;
    for (j = 0; j < 32768; j = j + 1) chip.mem[{7'd0, j[14:0]}] =
        {rom[{j[0], 1'b1, j[14:1]}], rom[{j[0], 1'b0, j[14:1]}]};
    for (j = 0; j < 65536; j = j + 61) begin    // these have to come from the download
        if (j[14]) chip.mem[{j[13:0], j[15]}][15:8] = 8'hxx; else chip.mem[{j[13:0], j[15]}][7:0] = 8'hxx;
    end
    repeat (9) @(posedge clk);
    init = 0;
    wait (dut.reset_cnt == 0);
    for (da = 0; da < 65536; da = da + 61) begin
        dl_addr = {da[13:0], da[15]}; dl_ds = {da[14], ~da[14]}; dl_data = rom[da]; #1000 dl_req = ~dl_req; #329000;
    end
    @(posedge clk);
    run = 1;
    wait (f == FRAMES);
    $display("rot %0d filter %0d break %0d: %0d clocks compared (%0d lit), %0d different; sprites %0d, %0d wrong, margin %0d ps, data changes %0d clocks after the latch; refresh every %0d ns at most; %0d chip errors",
        ROT, FILT, BREAK, cmp, lit, bad, rc, rbad, margin, hold_min, chip.t_ref_max / 1000, chip.errs);
    $display("  VSync %0d lines, %0d from it to the picture", vsl_q, bp_q);
    $finish;
end
endmodule
