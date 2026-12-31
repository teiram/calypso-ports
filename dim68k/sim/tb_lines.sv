// Random dots through dim_lines: each dot has to be exactly one pixel.
//   iverilog -g2012 -o tb tb_lines.sv ../rtl/dim_lines.sv && vvp tb [+width=560] [+twin]
`timescale 1ps/1ps
module tb_lines;
    // 28 periods of clk are exactly 25 of clk_pixel
    reg clk = 0, clkp = 0;
    always #17475 clk = ~clk;
    integer offset;
    initial begin
        if (!$value$plusargs("phase=%d", offset)) offset = 5000;
        #offset forever #19572 clkp = ~clkp;
    end

    integer width, twin;
    initial begin
        if (!$value$plusargs("width=%d", width)) width = 640;
        twin = $test$plusargs("twin");
    end

    function pat(input integer d, input integer l, input integer w);
        reg [31:0] n;
        begin n = d * 32'd2654435761 + l * 32'd40503 + w * 32'd977; n = (n ^ (n >> 13)) * 32'd1540483477; pat = n[17]; end
    endfunction

    // 896 dots, 279 lines, 225 with picture; the sync starts in the dot 720
    reg pix = 0, hs = 1, vs = 1, hb = 1, vb = 1;
    reg [4:0] a = 0, b = 0;
    integer d = 0, l = 0;
    reg phase = 0;
    always @(posedge clk) begin
        phase <= ~phase;
        if (phase) begin
            pix <= ~pix;
            hs <= ~(d >= 720 && d < 768); vs <= ~(l >= 243 && l < 259);
            hb <= d >= width; vb <= l >= 225;
            a <= {4'd0, pat(d, l, 0)}; b <= {4'd0, pat(d, l, twin)};
            d = d + 1;
            if (d == 896) begin d = 0; l = l == 278 ? 0 : l + 1; end
        end
    end

    wire ohs, ovs, ohb, ovb, second;
    wire [4:0] out;
    dim_lines dut(clk, pix, hs, vs, hb, vb, a, b, clkp, ohs, ovs, ohb, ovb, second, out);

    integer p = 0, row = 0, h = 0, v = 0, frames = 0, good = 0, bad = 0, errors = 0, left = 0, period = 0, high = 0, hw = 0, first_v = 0;
    reg hs_o = 1, vs_o = 1, hb_o = 1, vb_o = 1;
    always @(posedge clkp) begin
        hs_o <= ohs; vs_o <= ovs; hb_o <= ohb; vb_o <= ovb;
        h = h + 1;
        if (~ohs) hw = hw + 1;
        if (hs_o & ~ohs) begin
            if (frames > 2 && h != 800) errors = errors + 1;
            period = h; h = 0; hw = 1; v = v + 1;
        end
        if (vs_o & ~ovs) begin
            if (frames > 2 && v != 558) errors = errors + 1000;
            high = v; v = 0; frames = frames + 1; row = 0;
        end
        if (~ohb & ~ovb) begin
            if (hb_o) begin left = h; if (row == 0) first_v = v; end
            if (frames > 2) begin
                if (out[0] === pat(p, row / 2, second ? twin : 0) && second == row % 2) good = good + 1;
                else begin bad = bad + 1; if (bad < 6) $display("row %0d pixel %0d", row, p); end
            end
            p = p + 1;
        end
        if (~hb_o & ohb & ~vb_o) begin
            if (frames > 2 && p != width) errors = errors + 1;
            row = row + 1; p = 0;
        end
    end
    initial begin
        #90_000_000_000;
        $display("width %0d: %0d pixels right, %0d wrong, sync errors %0d; %0d clocks x %0d lines, picture %0d after the sync, line %0d",
            width, good, bad, errors, period, high, left, first_v);
        $finish;
    end
endmodule
