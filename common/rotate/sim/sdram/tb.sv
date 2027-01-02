`timescale 1ps/1ps
// rotate_sdram with the scandoubler, against an ideal memory with the same picture, and three ROM
// readers on a clock of 1/4: a new address every 16 clocks at the earliest, the data checked WAIT later.
module tb;
parameter integer ROT = 2, FILT = 1, FRAMES = 4, BREAK = 0, DUMP = 0, H = 40, WAIT = 48;
localparam integer W = 256, HT = 384, VT = H + 24, X0 = 0;
reg clk = 0;
always #5086 clk = ~clk;    // 98.3 MHz
reg clk_sd = 0;
initial begin #15758; forever begin clk_sd = 1; #5086 clk_sd = 0; #5086; end end    // 2 ns early, pad 2.5 ns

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
            hs <= !(px >= 300 && px < 332); vs <= !(py == H + 1);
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

// download: a byte every 330 ns, one of each 61 of the 128 KB (the others are already there)
reg [7:0] rom[0:131071];
reg dl_req = 0;
reg dl_active = 0;
reg [20:0] dl_addr = 0;
reg [7:0] dl_data = 0;
integer da;
// readers
reg [59:0] k = 0;
wire [47:0] rom_dout;
integer age[3];
integer len[3];
integer rc = 0;
integer rbad = 0;
integer late[3];
integer n;
reg [47:0] exp;
always @(posedge clk) for (n = 0; n < 3; n = n + 1) begin
    exp[n*16 +: 16] = {rom[{k[n*20 +: 16], 1'b1}], rom[{k[n*20 +: 16], 1'b0}]};
    if (run) begin
        age[n] <= age[n] + 1;
        if (rom_dout[n*16 +: 16] !== exp[n*16 +: 16] && age[n] > late[n]) late[n] <= age[n];
        if (age[n] == len[n]) begin
            rc = rc + 1;
            if (rom_dout[n*16 +: 16] !== exp[n*16 +: 16]) rbad = rbad + 1;
        end
        if (age[n] >= len[n] && t % 4 == 0) begin
            k[n*20 +: 20] <= $urandom & 20'h0ffff;
            age[n] <= 1;
            len[n] <= WAIT + ($urandom & 31);
        end
    end
end
initial for (n = 0; n < 3; n = n + 1) begin age[n] = 1; len[n] = 200; late[n] = 0; end

wire [15:0] dq;
wire [12:0] sa;
wire [1:0] sdqm, sba;
wire cs, ras, cas, we;
reg init = 1;
rotate_sdram #(.PORTS(3)) dut(.clk(clk), .init(init), .SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(sdqm[0]), .SDRAM_DQMH(sdqm[1]),
    .SDRAM_BA(sba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas),
    .dl_active(dl_active), .dl_req(dl_req), .dl_addr(dl_addr), .dl_data(dl_data),
    .rom_addr(k), .rom_dout(rom_dout),
    .vidin_req(ireq[1]), .vidin_frame(ifr[1][0]), .vidin_row(irow[1][9:0]), .vidin_col(icol[1][9:0]), .vidin_d(id[1]), .vidin_ack(iack[1]),
    .vidout_req(oreq[1]), .vidout_frame(ofr[1][0]), .vidout_row(orow[1][9:0]), .vidout_col(ocol[1][9:0]), .vidout_d(od[1]), .vidout_ack(oack[1]));
wire #2500 cs_d = cs;
wire #2500 ras_d = ras;
wire #2500 cas_d = cas;
wire #2500 we_d = we;
wire [11:0] #2500 a_d = sa[11:0];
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
    if (DUMP) fd = $fopen("dump.txt", "w");
    for (j = 0; j < 131072; j = j + 1) rom[j] = $random;
    for (j = 0; j < 65536; j = j + 1) chip.mem[j] = {rom[2*j + 1], rom[2*j]};
    for (j = 0; j < 131072; j = j + 61)     // these have to come from the download
        if (j % 2) chip.mem[j/2][15:8] = 8'hxx; else chip.mem[j/2][7:0] = 8'hxx;
    repeat (9) @(posedge clk);
    init = 0;
    wait (dut.reset_cnt == 0);
    dl_active = 1;
    for (da = 0; da < 131072; da = da + 61) begin
        dl_addr = da; dl_data = rom[da]; #1000 dl_req = ~dl_req; #329000;
    end
    dl_active = 0;
    @(posedge clk);
    run = 1;
    wait (f == FRAMES);
    $display("rot %0d filter %0d break %0d: %0d clocks compared (%0d lit), %0d different; ROM reads %0d, %0d wrong, the slowest %0d %0d %0d clocks; refresh every %0d ns at most; %0d chip errors",
        ROT, FILT, BREAK, cmp, lit, bad, rc, rbad, late[0], late[1], late[2], chip.t_ref_max / 1000, chip.errs);
    $display("  VSync %0d lines, %0d from it to the picture", vsl_q, bp_q);
    $finish;
end
endmodule
