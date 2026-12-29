// SDRAM controller for all the memories of the Alto: 4M x 16 (W9864G6),
// CL 2, at 47 MHz. SDRAM_CLK is 2 ns earlier than clk.
//
// In words:
//   000000  main memory, 256K
//   040000  frame buffer, 64 words per line
//   080000  disk image 0
//   200000  disk image 1
//
// The processor needs its two words in 28 clocks. The longest burst takes 12
// and the read itself 8.

module alto_sdram #(
    parameter INIT_CLOCKS = 10000
) (
    input clk,
    input reset,
    output reg ready,

    // Processor: pulses, up to two writes in a row
    input cpu_rd,
    input cpu_wr,
    input [17:0] cpu_addr,
    input [15:0] cpu_din,
    output reg [15:0] cpu_dout0,
    output reg [15:0] cpu_dout1,

    // Frame buffer writes: pulses
    input fb_we,
    input [9:0] fb_line,
    input [5:0] fb_col,
    input [15:0] fb_data,

    // Words of the disk controller: pulses
    input disk_rd,
    input disk_wr,
    input disk_drive,
    input [20:0] disk_addr,
    input [15:0] disk_din,
    output reg [15:0] disk_dout,

    // Loading and saving of images: held until ack
    input img_req,
    input img_we,
    input img_drive,
    input [20:0] img_addr,
    input [15:0] img_din,
    output reg [15:0] img_dout,
    output reg img_ack,

    // A line of the frame buffer for each change of video_req
    input video_req,
    input [9:0] video_line,
    output reg line_we,
    output reg [6:0] line_addr,
    output reg [15:0] line_data,

    output reg [11:0] sd_a,
    output reg [1:0] sd_ba,
    output reg sd_ras_n,
    output reg sd_cas_n,
    output reg sd_we_n,
    output reg [15:0] sd_dq_out,
    output reg sd_dq_oe,
    input [15:0] sd_dq_in
);

    localparam [2:0] CMD_NOP = 3'b111;
    localparam [2:0] CMD_ACTIVE = 3'b011;
    localparam [2:0] CMD_READ = 3'b101;
    localparam [2:0] CMD_WRITE = 3'b100;
    localparam [2:0] CMD_PRECHARGE = 3'b010;
    localparam [2:0] CMD_REFRESH = 3'b001;
    localparam [2:0] CMD_MODE = 3'b000;

    localparam [2:0] PORT_CPU = 3'd0;
    localparam [2:0] PORT_FB = 3'd1;
    localparam [2:0] PORT_DISK = 3'd2;
    localparam [2:0] PORT_IMG = 3'd3;
    localparam [2:0] PORT_VIDEO = 3'd4;
    localparam [2:0] PORT_NONE = 3'd7;

    // 4096 rows in 64 ms
    localparam [9:0] REFRESH_CLOCKS = 10'd700;
    localparam [2:0] VIDEO_BURSTS = 3'd5;

    /////////////////  REQUESTS  //////////////////////

    reg [33:0] cpu_fifo[2];
    reg [1:0] cpu_wcnt;
    reg cpu_rd_pend;
    reg [17:0] cpu_raddr;

    reg [31:0] fb_fifo[4];
    reg [1:0] fb_wp;
    reg [1:0] fb_rp;
    reg [2:0] fb_cnt;

    reg disk_rd_pend;
    reg disk_wr_pend;
    reg [21:0] disk_a;
    reg [15:0] disk_d;

    reg [2:0] video_sync;
    reg [2:0] video_left;
    reg [9:0] video_l;

    reg img_busy;

    reg [9:0] refresh_cnt;
    reg refresh_due;

    function [21:0] image_word;
        input drive;
        input [20:0] a;
        image_word = drive ? {1'b1, a} : {1'b0, a} + 22'h080000;
    endfunction

    /////////////////  STATE  /////////////////////////

    reg [14:0] init_cnt;
    reg init_done;

    reg busy;
    reg [3:0] step;
    reg [3:0] idle_step;
    reg [2:0] port;
    reg we;
    reg [7:0] col;
    reg [2:0] last;
    reg [2:0] idx;
    reg [15:0] wdata;

    // Data comes 4 clocks after the command: 1 to the chip, 2 of CL and the
    // input register
    reg [15:0] dq_r;
    reg [6:0] pipe[4];

    wire start = init_done & ~busy;
    wire sel_cpu_wr = start & cpu_wcnt != 2'd0;
    wire sel_cpu_rd = start & ~sel_cpu_wr & cpu_rd_pend;
    wire sel_cpu = sel_cpu_wr | sel_cpu_rd;
    wire sel_refresh = start & ~sel_cpu & refresh_due;
    wire sel_fb = start & ~sel_cpu & ~sel_refresh & fb_cnt != 3'd0;
    // Before the images: a sector is saved after its last word is in the RAM
    wire sel_disk = start & ~sel_cpu & ~sel_refresh & ~sel_fb & (disk_rd_pend | disk_wr_pend);
    wire sel_img = start & ~sel_cpu & ~sel_refresh & ~sel_fb & ~sel_disk & img_req & ~img_busy;
    wire sel_video = start & ~sel_cpu & ~sel_refresh & ~sel_fb & ~sel_disk & ~sel_img & video_left != 3'd0;

    reg [21:0] addr;
    always @(*) begin
        addr = {6'b000100, video_l, 6'd0} + {16'd0, 3'd5 - video_left, 3'd0};
        if (sel_cpu_wr) addr = {4'd0, cpu_fifo[0][33:16]};
        if (sel_cpu_rd) addr = {4'd0, cpu_raddr};
        if (sel_fb) addr = {6'b000100, fb_fifo[fb_rp][31:16]};
        if (sel_disk) addr = disk_a;
        if (sel_img) addr = image_word(img_drive, img_addr);
    end

    integer i;

    // No commands at power-up
    initial {sd_ras_n, sd_cas_n, sd_we_n} = CMD_NOP;

    always @(posedge clk) begin
        {sd_ras_n, sd_cas_n, sd_we_n} <= CMD_NOP;
        sd_dq_oe <= 1'b0;
        img_ack <= 1'b0;
        line_we <= 1'b0;

        /////////////  requests

        if (cpu_wr) begin
            cpu_fifo[cpu_wcnt[0] ^ sel_cpu_wr] <= {cpu_addr, cpu_din};
            if (~sel_cpu_wr) cpu_wcnt <= cpu_wcnt + 2'd1;
            if (sel_cpu_wr & cpu_wcnt == 2'd2) cpu_fifo[0] <= cpu_fifo[1];
        end else if (sel_cpu_wr) begin
            cpu_wcnt <= cpu_wcnt - 2'd1;
            cpu_fifo[0] <= cpu_fifo[1];
        end

        if (sel_cpu_rd) cpu_rd_pend <= 1'b0;
        if (cpu_rd) begin
            cpu_rd_pend <= 1'b1;
            cpu_raddr <= cpu_addr;
        end

        if (fb_we) begin
            fb_fifo[fb_wp] <= {fb_line, fb_col, fb_data};
            fb_wp <= fb_wp + 2'd1;
        end
        if (sel_fb) fb_rp <= fb_rp + 2'd1;
        fb_cnt <= fb_cnt + {2'd0, fb_we} - {2'd0, sel_fb};

        if (sel_disk) begin
            disk_rd_pend <= 1'b0;
            disk_wr_pend <= 1'b0;
        end
        if (disk_rd | disk_wr) begin
            disk_rd_pend <= disk_rd;
            disk_wr_pend <= disk_wr;
            disk_a <= image_word(disk_drive, disk_addr);
            disk_d <= disk_din;
        end

        if (sel_img) img_busy <= 1'b1;
        if (img_ack) img_busy <= 1'b0;

        video_sync <= {video_sync[1:0], video_req};
        if (sel_video) video_left <= video_left - 3'd1;
        if (video_sync[2] != video_sync[1]) begin
            video_left <= VIDEO_BURSTS;
            video_l <= video_line;
        end

        refresh_cnt <= refresh_cnt + 10'd1;
        if (sel_refresh) refresh_due <= 1'b0;
        if (refresh_cnt == REFRESH_CLOCKS) begin
            refresh_cnt <= 10'd0;
            refresh_due <= 1'b1;
        end

        /////////////  commands

        if (sel_refresh) begin
            {sd_ras_n, sd_cas_n, sd_we_n} <= CMD_REFRESH;
            busy <= 1'b1;
            step <= 4'd12;
            idle_step <= 4'd15;
            port <= PORT_NONE;
        end

        if (sel_cpu | sel_fb | sel_disk | sel_img | sel_video) begin
            {sd_ras_n, sd_cas_n, sd_we_n} <= CMD_ACTIVE;
            {sd_ba, sd_a} <= addr[21:8];
            col <= addr[7:0];
            busy <= 1'b1;
            step <= 4'd0;
            idx <= 3'd0;
            port <= sel_cpu ? PORT_CPU : sel_fb ? PORT_FB : sel_disk ? PORT_DISK : sel_img ? PORT_IMG : PORT_VIDEO;
            we <= sel_cpu_wr | sel_fb | (sel_disk & disk_wr_pend) | (sel_img & img_we);
            wdata <= sel_cpu ? cpu_fifo[0][15:0] : sel_fb ? fb_fifo[fb_rp][15:0] : sel_disk ? disk_d : img_din;
            last <= sel_cpu_rd ? 3'd1 : sel_video ? 3'd7 : 3'd0;
        end

        if (busy) begin
            step <= step + 4'd1;
            if (step == 4'd1) begin
                // The second word of the processor is addr^1
                {sd_ras_n, sd_cas_n, sd_we_n} <= we ? CMD_WRITE : CMD_READ;
                sd_a <= {1'b0, idx == last, 2'b00, col[7:3], port == PORT_CPU ? {col[2:1], col[0] ^ idx[0]} : col[2:0] | idx};
                sd_dq_out <= wdata;
                sd_dq_oe <= we;
                idx <= idx + 3'd1;
                step <= idx == last ? 4'd12 : 4'd1;
                // Precharge of the row, and before it the write recovery
                idle_step <= we ? 4'd14 : 4'd13;
            end
            if (step >= 4'd12 & step == idle_step) begin
                busy <= 1'b0;
                if (port == PORT_IMG & we) img_ack <= 1'b1;
            end
        end

        /////////////  data

        dq_r <= sd_dq_in;
        pipe[0] <= {busy & step == 4'd1 & ~we, port, idx};
        for (i = 1; i < 4; i = i + 1) pipe[i] <= pipe[i - 1];
        if (pipe[3][6]) begin
            case (pipe[3][5:3])
                PORT_CPU: begin
                    if (pipe[3][0]) cpu_dout1 <= dq_r;
                    else cpu_dout0 <= dq_r;
                end
                PORT_DISK: disk_dout <= dq_r;
                PORT_IMG: begin
                    img_dout <= dq_r;
                    img_ack <= 1'b1;
                end
                PORT_VIDEO: begin
                    line_we <= 1'b1;
                    line_data <= dq_r;
                end
                default: ;
            endcase
        end
        if (line_we) line_addr[5:0] <= line_addr[5:0] + 6'd1;
        if (video_sync[2] != video_sync[1]) line_addr <= {video_line[0], 6'd0};

        /////////////  start

        if (~init_done) begin
            init_cnt <= init_cnt + 15'd1;
            if (init_cnt == INIT_CLOCKS) begin
                {sd_ras_n, sd_cas_n, sd_we_n} <= CMD_PRECHARGE;
                sd_a <= 12'h400;
            end
            for (i = 1; i <= 8; i = i + 1)
                if (init_cnt == INIT_CLOCKS + 8*i) {sd_ras_n, sd_cas_n, sd_we_n} <= CMD_REFRESH;
            if (init_cnt == INIT_CLOCKS + 80) begin
                {sd_ras_n, sd_cas_n, sd_we_n} <= CMD_MODE;
                sd_a <= 12'h020;
                sd_ba <= 2'd0;
            end
            if (init_cnt == INIT_CLOCKS + 88) begin
                init_done <= 1'b1;
                ready <= 1'b1;
            end
        end

        if (reset) begin
            ready <= 1'b0;
            init_done <= 1'b0;
            init_cnt <= 15'd0;
            busy <= 1'b0;
            cpu_wcnt <= 2'd0;
            cpu_rd_pend <= 1'b0;
            fb_wp <= 2'd0;
            fb_rp <= 2'd0;
            fb_cnt <= 3'd0;
            disk_rd_pend <= 1'b0;
            disk_wr_pend <= 1'b0;
            video_left <= 3'd0;
            img_busy <= 1'b0;
            refresh_cnt <= 10'd0;
            refresh_due <= 1'b0;
            for (i = 0; i < 4; i = i + 1) pipe[i] <= 7'd0;
        end
    end

endmodule
