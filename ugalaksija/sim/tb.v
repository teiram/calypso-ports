module tb(
    input clk,
    input reset_n,
    input spi_sck,
    input spi_ss,
    input spi_di,
    input line_in,
    input dl,
    input dl_wr,
    input [26:0] dl_addr,
    input [7:0] dl_data,
    output playing,
    output [1:0] line_out,
    output video,
    output hsync,
    output vsync,
    output [3:0] r,
    output hs,
    output vs
);

    wire key_strobe;
    wire key_pressed;
    wire key_extended;
    wire [7:0] key_code;
    user_io #(.STRLEN(8), .SD_IMAGES(1)) user_io(
        .clk_sys(clk), .clk_sd(clk), .conf_str("Galaksij"), .SPI_CLK(spi_sck), .SPI_SS_IO(spi_ss), .SPI_MOSI(spi_di), .SPI_MISO(),
        .key_strobe(key_strobe), .key_pressed(key_pressed), .key_extended(key_extended), .key_code(key_code));

    wire loaded;
    wire tape_n;
    wire tape_rd;
    wire kbd_rd;
    tape_player tape_player(
        .clk(clk), .rewind(~reset_n), .download(dl), .wr(dl_wr), .addr(dl_addr), .din(dl_data),
        .tape_rd(tape_rd), .kbd_rd(kbd_rd), .loaded(loaded), .playing(playing), .tape_n(tape_n));

    galaksija galaksija(
        .SYS_CLK(clk), .RESET_IN_n(reset_n), .KEY_STROBE(key_strobe), .KEY_PRESSED(key_pressed),
        .KEY_EXTENDED(key_extended), .KEY_CODE(key_code), .BREAK(1'b0),
        .VIDEO_DATA(video), .VIDEO_HSYNC(hsync), .VIDEO_VSYNC(vsync), .LINE_IN(loaded ? tape_n : line_in),
        .LINE_OUT(line_out), .KBD_RD(kbd_rd), .TAPE_RD(tape_rd));

    wire hblank;
    wire vblank;
    wire hsync_out;
    wire vsync_out;
    video_frame video_frame(
        .clk(clk), .hsync_n(hsync), .vsync_n(vsync),
        .hblank(hblank), .vblank(vblank), .hsync_out_n(hsync_out), .vsync_out_n(vsync_out));

    mist_video #(.COLOR_DEPTH(6), .SD_HCNT_WIDTH(10), .USE_BLANKS(1'b1), .OUT_COLOR_DEPTH(4), .BIG_OSD(1'b1))
    mist_video(
        .clk_sys(clk), .SPI_SCK(1'b0), .SPI_SS3(1'b1), .SPI_DI(1'b0),
        .scanlines(2'b00), .ce_divider(3'd3), .scandoubler_disable(1'b0), .no_csync(1'b0), .ypbpr(1'b0),
        .rotate(2'b00), .blend(1'b0),
        .R({6{video}}), .G({6{video}}), .B({6{video}}),
        .HBlank(hblank), .VBlank(vblank), .HSync(hsync_out), .VSync(vsync_out),
        .VGA_R(r), .VGA_G(), .VGA_B(), .VGA_HS(hs), .VGA_VS(vs));

endmodule
