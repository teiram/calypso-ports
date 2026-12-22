// The picture of a known pattern through vga_lines: each dot has to appear exactly once
`timescale 1ps/1ps
module tb_vga;
    reg clk = 0, clkp = 0, ce = 0, tv = 0;
    // 35.5 and 27 MHz: exactly 71 to 54
    always #14094 clk = ~clk;
    initial begin #7777 forever #18531 clkp = ~clkp; end // 27 MHz
    reg [10:0] h = 0; reg [8:0] v = 0; reg [3:0] color = 0;
    function [3:0] pat(input [10:0] a, input [8:0] b); pat = (a * 7 + b * 3 + (a >> 4)) ^ (b >> 2); endfunction
    always @(posedge clk) begin
        ce <= ~ce;
        if (ce) begin color <= pat(h, v); h <= h == 1135 ? 0 : h + 1; if (h == 1135) v <= v == 311 ? 0 : v + 1; end
    end
    reg wide = 1; wire hs, vs, hb, vb; wire [3:0] r, g, b;
    vga_lines dut(clk, ce, h, v, color, clkp, tv, wide, 2'd0, hs, vs, hb, vb, r, g, b);
    function [11:0] rgb(input [3:0] c); reg [3:0] on, off; begin on = c[3] ? 15 : 10; off = c == 8 ? 5 : 0; rgb = {c[1] ? on : off, c[2] ? on : off, c[0] ? on : off}; end endfunction
    // the average of the dots that a pixel covers, with exact numbers
    function integer lev(input integer d, input integer vv, input integer ch); reg [3:0] c; begin c = pat(d, vv); lev = (ch == 0 ? c[1] : ch == 1 ? c[2] : c[0]) ? (c[3] ? 3 : 2) : c == 8 ? 1 : 0; end endfunction
    function [3:0] want(input integer p, input integer vv, input integer ch);
        integer a, d, s, e, w;
        begin
            if (wide) want = 5 * lev(114 + p, vv, ch);
            else begin
                a = 330 + 32 * p; s = 0; // 1/25 of a dot: 13.2 dots
                for (d = a / 25; d * 25 < a + 32; d = d + 1) begin
                    e = (d * 25 + 25 < a + 32 ? d * 25 + 25 : a + 32); w = e - (d * 25 > a ? d * 25 : a);
                    s = s + w * lev(d, vv, ch);
                end
                want = (s * 5 + 16) / 32;
            end
        end
    endfunction
    integer px = 0, row = 0, hcnt = 0, vcnt = 0, bad = 0, hsbad = 0, good = 0, frames = 0, period = 0, sub = 0, step; reg ohs = 1, ovs = 1, ohb = 1; reg [3:0] wr, wg, wb;
    always @(posedge clkp) begin
        step = tv ? 2 : 1; hcnt = hcnt + 1; ohs <= hs; ovs <= vs; ohb <= hb;
        if (ohs & ~hs) begin if (frames > 1 && hcnt != 864 * step) hsbad = hsbad + 1; period = hcnt; hcnt = 0; vcnt = vcnt + 1; end
        if (ovs & ~vs) begin if (frames > 1 && vcnt != (tv ? 312 : 624)) hsbad = hsbad + 1000; vcnt = 0; frames = frames + 1; end
        if (vb) row = 0;
        if (~hb) begin
            if (frames > 0 && ~vb && sub % step == 0 && px < 714) begin
                wr = want(px, tv ? row : row / 2, 0); wg = want(px, tv ? row : row / 2, 1); wb = want(px, tv ? row : row / 2, 2);
                if ({r, g, b} !== {wr, wg, wb}) begin bad = bad + 1; if (bad < 6) $display("row %0d pixel %0d: %h, expected %h", row, px, {r,g,b}, {wr,wg,wb}); end else good = good + 1;
            end
            sub = sub + 1; if (sub % step == 0) px = px + 1;
        end
        if (~ohb & hb) begin if (frames > 1 && ~vb && px != 720) hsbad = hsbad + 1; if (~vb) row = row + 1; px = 0; sub = 0; end
    end
    initial begin
        if ($test$plusargs("original")) wide = 0;
        if ($test$plusargs("tv")) tv = 1;
        #48_000_000_000;
        $display("%s %s: %0d pixels right, %0d wrong, sync errors %0d, %0d clocks per line", wide ? "wide" : "original", tv ? "television" : "monitor", good, bad, hsbad, period); $finish;
    end
endmodule
