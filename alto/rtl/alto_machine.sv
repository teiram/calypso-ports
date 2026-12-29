// The Alto with its memories in the SDRAM, the disk images and the picture.

module alto_machine #(
    parameter INIT_CLOCKS = 10000
) (
    input clk,
    input clk_vid,
    input init,
    input reset,
    // 3K of control RAM instead of the Mesa ROM. It changes with a reset
    input ram3k,
    input [1:0] video_mode,
    input [1:0] border,

    input [63:0] keys,
    input [2:0] mouse_buttons,
    input mouse_strobe,
    input signed [8:0] mouse_dx,
    input signed [8:0] mouse_dy,

    input [1:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_dout,
    input sd_dout_strobe,
    output [7:0] sd_din,
    output loading,
    output unsaved,

    output [1:0] pixels,
    output [1:0] frame,
    output gray,
    output hsync,
    output vsync,
    output hblank,
    output vblank,

    output [11:0] sd_a,
    output [1:0] sd_ba,
    output sd_ras_n,
    output sd_cas_n,
    output sd_we_n,
    output [15:0] sd_dq_out,
    output sd_dq_oe,
    input [15:0] sd_dq_in
);

    /////////////////  RESET  /////////////////////////

    // The Alto starts by itself with the first disk. Later ones can be
    // changed with the machine on
    wire ram_ready;
    wire [1:0] loaded;
    reg on;
    reg core_reset;
    reg ram3k_r;

    always @(posedge clk) begin
        if (loaded[0]) on <= 1'b1;
        if (init) on <= 1'b0;
        core_reset <= init | reset | ~ram_ready | ~on;
        if (core_reset) ram3k_r <= ram3k;
    end

    /////////////////  CORE  //////////////////////////

    wire mem_rd;
    wire mem_wr;
    wire [17:0] mem_addr;
    wire [15:0] mem_din;
    wire [15:0] mem_dout0;
    wire [15:0] mem_dout1;

    wire disk_rd;
    wire disk_wr;
    wire disk_drive;
    wire [20:0] disk_addr;
    wire [15:0] disk_din;
    wire [15:0] disk_dout;

    wire fb_we;
    wire [9:0] fb_line;
    wire [5:0] fb_col;
    wire [15:0] fb_data;

    alto_core alto_core(
        .clk(clk),
        .reset(core_reset),
        .ram3k(ram3k_r),

        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .mem_addr(mem_addr),
        .mem_din(mem_din),
        .mem_dout0(mem_dout0),
        .mem_dout1(mem_dout1),

        .disk_loaded(loaded),
        .img_rd(disk_rd),
        .img_wr(disk_wr),
        .img_drive(disk_drive),
        .img_addr(disk_addr),
        .img_din(disk_din),
        .img_dout(disk_dout),

        .fb_we(fb_we),
        .fb_line(fb_line),
        .fb_col(fb_col),
        .fb_data(fb_data),

        .keys(keys),
        .mouse_buttons(mouse_buttons),
        .mouse_strobe(mouse_strobe),
        .mouse_dx(mouse_dx),
        .mouse_dy(mouse_dy)
    );

    /////////////////  IMAGES  ////////////////////////

    wire img_req;
    wire img_we;
    wire img_drive;
    wire [20:0] img_addr;
    wire [15:0] img_din;
    wire [15:0] img_dout;
    wire img_ack;

    alto_images alto_images(
        .clk(clk),
        .reset(init),

        .img_mounted(img_mounted),
        .img_size(img_size),
        .loaded(loaded),
        .loading(loading),
        .unsaved(unsaved),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_dout(sd_dout),
        .sd_dout_strobe(sd_dout_strobe),
        .sd_din(sd_din),

        .disk_wr(disk_wr),
        .disk_drive(disk_drive),
        .disk_addr(disk_addr),

        .ram_req(img_req),
        .ram_we(img_we),
        .ram_drive(img_drive),
        .ram_addr(img_addr),
        .ram_din(img_din),
        .ram_dout(img_dout),
        .ram_ack(img_ack)
    );

    /////////////////  VIDEO  /////////////////////////

    wire line_req;
    wire [9:0] line;
    wire line_we;
    wire [6:0] line_addr;
    wire [15:0] line_data;

    alto_video alto_video(
        .clk_vid(clk_vid),
        .enable(on),
        .mode(video_mode),
        .border(border),

        .line_req(line_req),
        .line(line),

        .clk_sys(clk),
        .line_we(line_we),
        .line_addr(line_addr),
        .line_data(line_data),

        .pixels(pixels),
        .frame(frame),
        .gray(gray),
        .hsync(hsync),
        .vsync(vsync),
        .hblank(hblank),
        .vblank(vblank)
    );

    /////////////////  SDRAM  /////////////////////////

    alto_sdram #(
        .INIT_CLOCKS(INIT_CLOCKS))
    alto_sdram(
        .clk(clk),
        .reset(init),
        .ready(ram_ready),

        .cpu_rd(mem_rd),
        .cpu_wr(mem_wr),
        .cpu_addr(mem_addr),
        .cpu_din(mem_din),
        .cpu_dout0(mem_dout0),
        .cpu_dout1(mem_dout1),

        .fb_we(fb_we),
        .fb_line(fb_line),
        .fb_col(fb_col),
        .fb_data(fb_data),

        .disk_rd(disk_rd),
        .disk_wr(disk_wr),
        .disk_drive(disk_drive),
        .disk_addr(disk_addr),
        .disk_din(disk_din),
        .disk_dout(disk_dout),

        .img_req(img_req),
        .img_we(img_we),
        .img_drive(img_drive),
        .img_addr(img_addr),
        .img_din(img_din),
        .img_dout(img_dout),
        .img_ack(img_ack),

        .video_req(line_req),
        .video_line(line),
        .line_we(line_we),
        .line_addr(line_addr),
        .line_data(line_data),

        .sd_a(sd_a),
        .sd_ba(sd_ba),
        .sd_ras_n(sd_ras_n),
        .sd_cas_n(sd_cas_n),
        .sd_we_n(sd_we_n),
        .sd_dq_out(sd_dq_out),
        .sd_dq_oe(sd_dq_oe),
        .sd_dq_in(sd_dq_in)
    );

endmodule
