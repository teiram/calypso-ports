`timescale 1ns/1ps
// Loader + SDRAM controller + model + line fetch + video: loads a game file through the
// ioctl interface, then dumps the second frame as frame.ppm (dither off).
module tb_video;
    reg clk_sys = 0;
    reg clk_vid = 0;
    always #5.868 clk_sys = ~clk_sys;   // 85.2 MHz
    always #17.606 clk_vid = ~clk_vid;  // 28.4 MHz

    reg init = 1;
    reg ioctl_download = 0;
    reg ioctl_wr = 0;
    reg [24:0] ioctl_addr = 0;
    reg [7:0] ioctl_dout = 0;

    wire [7:0] mcu_id;
    wire conf_wr;
    wire [6:0] conf_addr;
    wire [7:0] conf_data;
    wire img_wr;
    wire [21:0] img_addr;
    wire [15:0] img_data;
    wire pal_wr;
    wire [7:0] pal_addr;
    wire [23:0] pal_data;
    wire rom_wr;
    wire [11:0] rom_addr;
    wire [7:0] rom_data;

    gnw_loader loader(
        .clk(clk_sys),
        .ioctl_download(ioctl_download),
        .ioctl_wr(ioctl_wr),
        .ioctl_addr(ioctl_addr),
        .ioctl_dout(ioctl_dout),
        .mcu_id(mcu_id),
        .conf_wr(conf_wr),
        .conf_addr(conf_addr),
        .conf_data(conf_data),
        .sdram_wr(img_wr),
        .sdram_addr(img_addr),
        .sdram_data(img_data),
        .pal_wr(pal_wr),
        .pal_addr(pal_addr),
        .pal_data(pal_data),
        .rom_wr(rom_wr),
        .rom_addr(rom_addr),
        .rom_data(rom_data)
    );

    wire [15:0] dq;
    wire [11:0] a;
    wire [1:0] ba;
    wire ncs, nras, ncas, nwe;
    wire ready;
    wire rd_req;
    wire [21:0] rd_addr;
    wire rd_valid;
    wire [15:0] rd_data;

    gnw_sdram sdram(
        .clk(clk_sys),
        .init(init),
        .SDRAM_DQ(dq),
        .SDRAM_A(a),
        .SDRAM_BA(ba),
        .SDRAM_DQML(),
        .SDRAM_DQMH(),
        .SDRAM_nCS(ncs),
        .SDRAM_nRAS(nras),
        .SDRAM_nCAS(ncas),
        .SDRAM_nWE(nwe),
        .SDRAM_CKE(),
        .ready(ready),
        .wr_req(img_wr),
        .wr_addr(img_addr),
        .wr_data(img_data),
        .rd_req(rd_req),
        .rd_addr(rd_addr),
        .rd_len(11'd1080),
        .rd_valid(rd_valid),
        .rd_data(rd_data)
    );

    sdram_model model(
        .clk(clk_sys),
        .dq(dq),
        .a(a),
        .ba(ba),
        .ncs(ncs),
        .nras(nras),
        .ncas(ncas),
        .nwe(nwe)
    );

    // segment drive: H strobes rows 0..3 with that row's segA/segB/Bs (as mkgame.py)
    reg [3:0] H = 4'b0001;
    reg [15:0] seg_a_in;
    reg [15:0] seg_b_in;
    reg seg_s_in;
    integer hrow = 0;
    integer hcnt = 0;
    always @(posedge clk_sys) begin
        hcnt <= hcnt + 1;
        if (hcnt == 50) begin
            hcnt <= 0;
            hrow = (hrow + 1) % 4;
            H <= 4'b0001 << hrow;
            seg_a_in <= 16'hA5C3 ^ (hrow * 16'h1111);
            seg_b_in <= 16'h0FF0 ^ (hrow * 16'h2222);
            seg_s_in <= (4'b0101 >> hrow) & 1;
        end
    end

    reg show = 0;
    wire frame_tgl, line_tgl;
    wire [8:0] line_y;
    wire lb_wr;
    wire [10:0] lb_addr;
    wire [7:0] lb_data;

    gnw_line_fetch fetch(
        .clk(clk_sys),
        .enable(show),
        .seg_a_in(seg_a_in),
        .seg_b_in(seg_b_in),
        .seg_s_in(seg_s_in),
        .h_in(H),
        .frame_tgl(frame_tgl),
        .line_tgl(line_tgl),
        .line_y(line_y),
        .rd_req(rd_req),
        .rd_addr(rd_addr),
        .rd_valid(rd_valid),
        .rd_data(rd_data),
        .lb_wr(lb_wr),
        .lb_addr(lb_addr),
        .lb_data(lb_data)
    );

    wire [7:0] r, g, b;
    wire hs_n, vs_n, hblank, vblank;

    gnw_video video(
        .clk_sys(clk_sys),
        .clk_vid(clk_vid),
        .lb_wr(lb_wr),
        .lb_addr(lb_addr),
        .lb_data(lb_data),
        .pal_wr(pal_wr),
        .pal_addr(pal_addr),
        .pal_data(pal_data),
        .enable(1'b1),
        .dither(1'b0),
        .frame_tgl(frame_tgl),
        .line_tgl(line_tgl),
        .line_y(line_y),
        .r(r),
        .g(g),
        .b(b),
        .hsync_n(hs_n),
        .vsync_n(vs_n),
        .hblank(hblank),
        .vblank(vblank)
    );

    // line fetch timing: every line must be complete before it is displayed
    integer fetch_start;
    integer worst = 0;
    integer fetches = 0;
    integer cyc = 0;
    always @(posedge clk_sys) begin
        cyc <= cyc + 1;
        if (rd_req) fetch_start = cyc;
        if (lb_wr && lb_addr[9:0] == 10'd719) begin
            fetches = fetches + 1;
            if (cyc - fetch_start > worst) worst = cyc - fetch_start;
        end
    end

    // raster checks
    integer hs_fall = -1, line_len = 0, hs_len = 0, vcount = 0;
    reg old_hs = 1, old_vs = 1;
    integer vclk = 0;
    always @(posedge clk_vid) begin
        vclk <= vclk + 1;
        old_hs <= hs_n;
        old_vs <= vs_n;
        if (old_hs & ~hs_n) begin
            if (hs_fall >= 0) line_len = vclk - hs_fall;
            hs_fall = vclk;
            vcount = vcount + 1;
        end
        if (~old_hs & hs_n) hs_len = vclk - hs_fall;
    end

    // frame capture
    integer fd;
    integer frames = 0;
    integer px = 0;
    integer capture = 0;
    reg old_vb = 1;
    always @(posedge clk_vid) begin
        old_vb <= vblank;
        if (old_vb & ~vblank && show) begin
            frames = frames + 1;
            if (frames == 2) begin
                capture = 1;
                fd = $fopen("frame.ppm", "wb");
                $fwrite(fd, "P6\n720 480\n255\n");
            end
        end
        if (capture && !hblank && !vblank) begin
            $fwrite(fd, "%c%c%c", r, g, b);
            px = px + 1;
            if (px == 720*480) begin
                $fclose(fd);
                capture = 0;
            end
        end
    end

    // load the game file
    integer gf, n, k;
    reg [7:0] filebuf [0:2*1024*1024-1];
    initial begin
        gf = $fopen(`GAME, "rb");
        n = $fread(filebuf, gf);
        $fclose(gf);
        $display("game file %0d bytes", n);
        repeat (20) @(posedge clk_sys);
        init = 0;
        wait (ready);
        @(posedge clk_sys);
        ioctl_download <= 1;
        for (k = 0; k < n; k = k + 1) begin
            repeat (`BYTE_CLKS - 1) @(posedge clk_sys);
            ioctl_wr <= 1;
            ioctl_addr <= k;
            ioctl_dout <= filebuf[k];
            @(posedge clk_sys);
            ioctl_wr <= 0;
        end
        repeat (10) @(posedge clk_sys);
        ioctl_download <= 0;
        $display("loaded, mcu id %0d, conf %0d", mcu_id, loader.conf_size);
        show <= 1;
        wait (frames == 2);
        wait (capture == 0);
        $display("line length %0d, hsync %0d clocks", line_len, hs_len);
        $display("fetches %0d, slowest %0d clocks (budget %0d)", fetches, worst, 2700);
        $display("SDRAM model errors: %0d", model.errors);
        $finish;
    end

    // ROM and palette checks
    integer rom_errs = 0;
    always @(posedge clk_sys) begin
        if (rom_wr && rom_data !== filebuf[n - 26 - 4096 + rom_addr]) rom_errs = rom_errs + 1;
    end
    final $display("ROM byte errors: %0d", rom_errs);
endmodule
