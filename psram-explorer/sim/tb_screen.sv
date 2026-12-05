`timescale 1ns/1ps
// Renders one frame of screen.sv to sim/frame.ppm (sample values, eye of K=12)
module tb_screen;
parameter integer VCO = 1;
reg clk = 0; always #1 clk = ~clk;
wire [9:0] eye_addr; reg [1:0] eye_q;
always @(posedge clk) eye_q <= eye_addr >= 99 && eye_addr <= 153 ? 2'd1 :
    (eye_addr == 98 || eye_addr == 154) ? 2'd2 : 2'd3;
wire hs, vs, hb, vb; wire [7:0] r, g, b;
screen dut(.clk(clk), .k(5'd12), .vco(VCO[1:0]), .rq(16'h1000), .mhz_bcd(16'h1080), .gap(6'd3), .bl(5'd1), .pll_err(1'b0),
    .cal_st(3'd2), .npts(10'd384), .eye_start(10'd99), .eye_len(10'd55), .cap_pt(10'd126), .offset(-8'sd5),
    .test_rd(1'b1), .progress(8'h5a), .passes(32'd1234), .errors(32'd0), .last_errors(32'd0), .badbits(16'h0000),
    .have_err(1'b1), .first_addr(22'h66), .first_exp(16'hF96E), .first_got(16'hFF90), .first_pass(32'd3),
    .eye_addr(eye_addr), .eye_q(eye_q),
    .hs(hs), .vs(vs), .hblank(hb), .vblank(vb), .r(r), .g(g), .b(b));
integer f, x, y, frame = 0, n = 0;
reg vs_d = 1;
always @(posedge clk) begin
    vs_d <= vs;
    if (vs_d && !vs) begin
        frame = frame + 1;
        if (frame == 2) begin f = $fopen("sim/frame.ppm"); $fwrite(f, "P3 640 480 255\n"); n = 0; end
        if (frame == 3) begin $fclose(f); $display("pixels=%0d", n); $finish; end
    end
    if (frame == 2 && !hb && !vb) begin $fwrite(f, "%0d %0d %0d\n", r, g, b); n = n + 1; end
end
endmodule
