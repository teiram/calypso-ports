// Random accesses in every port of the SDRAM at the same time, compared with a copy
`timescale 1ps/1ps
module tb_sdram;
    parameter SEED = 1, MS = 6;
    localparam T = 10000;
    reg clk = 0, ck = 0, clk50 = 0, clk25 = 0; int n = 0;
    initial begin #100000; forever begin clk = 1; clk50 = (n % 2 == 0); if (n % 4 == 0) clk25 = 1; if (n % 4 == 2) clk25 = 0; n++; #(T/2) clk = 0; #(T/2); end end
    initial begin #(100000 + T - 2000 + 1000); forever begin ck = 1; #(T/2) ck = 0; #(T/2); end end
    reg init = 1; initial #200000 init = 0;

    wire [3:0] pos; wire en50, cpu_en, idle_next, idle;
    frame_gen fg(.clk(clk), .clk_vera(clk25), .pos(pos), .clk50_en(en50), .cpu_en(cpu_en), .idle_next(idle_next), .idle(idle));

    wire [15:0] dq; wire [11:0] a; wire [1:0] ba; wire ml, mh, cs, we, ras, cas, cke; int err_chip; wire ready;
    wire [5:0] rq, gnt, dv; wire [89:0] ra; wire sec; wire [31:0] rdata; wire vr, vg; wire [14:0] va; wire [31:0] vd; wire [3:0] vm;
    reg mr = 0, mw = 0; reg [21:0] ma = 0; reg [7:0] md = 0; wire [7:0] mq;
    wire [15:0] dqi; wire #1000 cs_ = cs, ras_ = ras, cas_ = cas, we_ = we; wire [11:0] #1000 a_ = a; wire [1:0] #1000 ba_ = ba, dm_ = {mh, ml};
    sdram_x16 dut(.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CKE(cke),
        .init(init), .clk(clk), .pos(pos), .idle_next(idle_next), .ready(ready), .rd_req(rq), .rd_addr(ra), .rd_gnt(gnt), .rd_dv(dv), .rd_second(sec), .rd_data(rdata),
        .vw_req(vr), .vw_addr(va), .vw_data(vd), .vw_mask(vm), .vw_gnt(vg), .m_req(mr && !idle), .m_we(mw), .m_addr(ma), .m_din(md), .m_dout(mq));
    sdram_model chip(.clk(ck), .cke(cke), .ncs(cs_), .nras(ras_), .ncas(cas_), .nwe(we_), .ba(ba_), .a(a_), .dqm(dm_), .dq(dq), .dq_driven(dut.dq_oe[0]), .errors(err_chip));

    int s3 = SEED; initial begin #1000; for (int i = 0; i < 32768; i++) begin reg [31:0] d; d = $urandom; sh[i] = d; for (int b = 0; b < 2; b++) {chip.mem[{1'b0, b[0], 4'd0, i[14:0], 1'b1}], chip.mem[{1'b0, b[0], 4'd0, i[14:0], 1'b0}]} = d; end end
    reg acc_v = 0, wrt = 0, port = 0; reg [16:0] vaddr = 0; reg [31:0] vdat = 0; reg [7:0] vnib = 0; wire done, dport, ovf; wire [7:0] vq;
    vram_cpu vc(.clk_vera(clk25), .clk(clk), .reset(!ready), .access(acc_v), .write(wrt), .port(port), .addr(vaddr), .wrdata(vdat), .wrnibbles(vnib), .done(done), .done_port(dport), .rddata(vq),
        .rd_req(rq[5]), .rd_addr(ra[89:75]), .rd_gnt(gnt[5]), .rd_dv(dv[5]), .rd_second(sec), .rd_data(rdata), .wr_req(vr), .wr_addr(va), .wr_data(vd), .wr_mask(vm), .wr_gnt(vg), .overflow(ovf));

    reg [31:0] sh[0:32767]; reg [7:0] cm[0:4194303]; reg [4194303:0] known = 0; int err = 0, nm = 0, nv = 0, nr[5], lat[5], maxl[5]; int seed = SEED; longint tv[$]; reg [8:0] exp_q[$]; longint vmax = 0, vsum = 0;
    // the port of the CPU, every access after the last: phase 0 fills, phase 1 random
    int fill = 0, gapc = 0, quiet = 0; reg go = 0; reg verify = 0;
    always @(posedge clk25) if (ready) begin
        acc_v <= 0;
        if (done) begin if (exp_q.size() == 0 || exp_q[0] !== {dport, vq}) begin err++; if (err < 10) $display("%0t port read %b %h, right %h", $time, dport, vq, exp_q.size() ? exp_q[0] : 9'h1ff); end
            if (tv.size()) begin longint d; d = $time - tv.pop_front(); vsum += d; if (d > vmax) vmax = d; end if (exp_q.size()) void'(exp_q.pop_front()); nv++; end
        if (gapc > 0) gapc <= gapc - 1;
        else if (fill < 512) begin reg [31:0] d; d = $urandom; acc_v <= 1; wrt <= 1; vaddr <= {fill[14:0], 2'b00}; vdat <= d; vnib <= 8'hff; sh[fill] = d; fill <= fill + 1; gapc <= 5; end
        else begin reg [31:0] r, d; reg [14:0] w; go <= 1; r = $urandom; d = $urandom; w = {1'b0, r[13:0]}; // lower half, the readers use the other
            acc_v <= 1; wrt <= r[20] && !verify; port <= r[21]; vaddr <= {w, r[15:14]}; vdat <= d; vnib <= r[22] ? 8'hff : r[23] ? (8'h03 << (2*r[15:14])) : r[31:24];
            if (r[20] && !verify) begin reg [7:0] nb; nb = r[22] ? 8'hff : r[23] ? (8'h03 << (2*r[15:14])) : r[31:24]; for (int i = 0; i < 8; i++) if (nb[i]) sh[w][i*4 +: 4] = d[i*4 +: 4]; end
            else begin exp_q.push_back({r[21], sh[w][r[15:14]*8 +: 8]}); tv.push_back($time); end
            gapc <= (r[19:16] == 0) ? 0 : 5 + r[18:17]; end end

    // the renderers
    genvar g; generate for (g = 0; g < 5; g++) begin : R
        reg [14:0] ad = 0; reg st = 0; wire ak; wire [31:0] q; reg nl = 0; int s2 = SEED * 7 + g; int t0 = 0; int rest = 0;
        vram_reader #(.AHEAD(g == 4 ? 2 : g >= 2 ? 1 : 0)) r(.clk(clk), .en(en50), .new_line(nl), .bus_addr(ad), .bus_strobe(st && !ak), .bus_ack(ak), .bus_data(q), .req(rq[g]), .req_addr(ra[g*15 +: 15]), .gnt(gnt[g]), .dv(dv[g]), .second(sec), .data(rdata));
        always @(posedge clk50) begin reg [31:0] x; nl <= 0; if (go) begin
            if (st && ak) begin st <= 0; nr[g]++; lat[g] += n - t0; if (n - t0 > maxl[g]) maxl[g] = n - t0; if (q !== sh[ad]) begin err++; if (err < 10) $display("%0t reader %0d at %h: %h, right %h", $time, g, ad, q, sh[ad]); end rest <= (g == 4) ? 3 : (g >= 2) ? 20 : 7; end
            else if (!st && rest == 0) begin x = $urandom; st <= 1; t0 = n; ad <= (x[17] || (g >= 2 && x[16:15] != 0)) ? (g == 4 && x[30] ? ad - 15'd1 : g >= 2 ? ad + 15'd1 : ad ^ 15'd1) | 15'h4000 : {1'b1, x[13:0]}; if (x[25:18] == 0) begin nl <= 1; st <= 0; end end
            else if (rest > 0) rest <= rest - 1; end end
    end endgenerate

    // the CPU: its edge is the one of 25 MHz at pos 9
    reg m_was = 0; always @(posedge clk25) if (ready && cpu_en) begin begin reg [31:0] x;
        if (mr && !mw) begin nm++; if (known[ma] && mq !== cm[ma]) begin err++; if (err < 10) $display("%0t CPU at %h: %h, right %h", $time, ma, mq, cm[ma]); end end
        x = $urandom; mr <= (x[31:29] != 0); mw <= x[28] & x[27]; ma <= x[26] ? {x[0], 9'd5, x[12:1]} : (x[25] ? ma + 1 : x[21:0]); md <= x[23:16]; end end
    always @(posedge clk) if (pos == 0 && mr && mw && !idle) begin cm[ma] = md; known[ma] = 1; end

    initial begin #(longint'(MS) * 1000000000 / 10 * 10);
        $display("errors %0d, of the chip %0d, overflow %b | CPU reads %0d, port reads %0d (mean %0d ns, longest %0d ns), refreshes %0d, longest time without one %0d ns", err, err_chip, ovf, nm, nv, vsum / nv / 1000, vmax / 1000, chip.refs, chip.max_ref / 1000);
        for (int i = 0; i < 5; i++) $display("  reader %0d: %0d words, mean %0d.%0d, longest %0d clocks of 100 MHz", i, nr[i], lat[i] / nr[i], (lat[i] * 10 / nr[i]) % 10, maxl[i]); $finish; end
endmodule
