// lynx_video: every pixel of a frame in the three orientations, and the raster timing.
`timescale 1ns/1ps
module tb_video;
    reg clk_sys = 1'b0;
    reg clk_vid = 1'b0;
    always #7.8125 clk_sys = ~clk_sys;
    always #19.53125 clk_vid = ~clk_vid;

    reg pixel_we = 1'b0;
    reg [13:0] pixel_addr;
    reg [11:0] pixel_data;
    reg [1:0] orientation = 2'd0;
    wire [3:0] r;
    wire [3:0] g;
    wire [3:0] b;
    wire hsync_n;
    wire vsync_n;
    wire hblank;
    wire vblank;

    lynx_video dut(
        .clk_sys(clk_sys),
        .clk_vid(clk_vid),
        .pixel_we(pixel_we),
        .pixel_addr(pixel_addr),
        .pixel_data(pixel_data),
        .orientation(orientation),
        .r(r),
        .g(g),
        .b(b),
        .hsync_n(hsync_n),
        .vsync_n(vsync_n),
        .hblank(hblank),
        .vblank(vblank)
    );

    reg [11:0] ref_fb[16319:0];
    integer errors = 0;
    integer i;
    integer o;
    integer x;
    integer y;
    integer hs_len;
    integer vs_len;
    reg [11:0] e;

    function [11:0] want(input integer o, input integer x, input integer y);
        integer sx;
        integer sy;
        begin
            want = 12'd0;
            if (o == 0) begin
                if (y >= 36 && y < 444) want = ref_fb[((y - 36)/4)*160 + x/4];
            end else if (x >= 167 && x < 473) begin
                sx = (x - 167)/3;
                sy = y/3;
                want = o == 1 ? ref_fb[(101 - sx)*160 + sy] : ref_fb[sx*160 + 159 - sy];
            end
        end
    endfunction

    initial begin
        for (i = 0; i < 16320; i = i + 1) begin
            ref_fb[i] = $urandom;
            @(negedge clk_sys);
            pixel_we = 1'b1;
            pixel_addr = i;
            pixel_data = ref_fb[i];
        end
        @(negedge clk_sys);
        pixel_we = 1'b0;

        for (o = 0; o < 3; o = o + 1) begin
            orientation = o;
            // the change takes effect in the next frame
            @(negedge vblank);
            @(negedge vblank);
            hs_len = 0;
            vs_len = 0;
            for (y = 0; y < 525; y = y + 1) begin
                for (x = 0; x < 800; x = x + 1) begin
                    @(negedge clk_vid);
                    e = (x < 640 && y < 480) ? want(o, x, y) : 12'd0;
                    if ({r, g, b} !== e || hblank !== (x >= 640) || vblank !== (y >= 480)) begin
                        errors = errors + 1;
                        if (errors < 10) $display("o %0d x %0d y %0d: %h, expected %h", o, x, y, {r, g, b}, e);
                    end
                    hs_len = hs_len + !hsync_n;
                    vs_len = vs_len + !vsync_n;
                end
            end
            if (hs_len != 96*525 || vs_len != 2*800) begin
                errors = errors + 1;
                $display("sync widths %0d %0d", hs_len, vs_len);
            end
        end
        if (errors != 0) $fatal(1, "TB FAIL: %0d errors", errors);
        $display("TB PASS");
        $finish;
    end
endmodule
