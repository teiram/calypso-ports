//============================================================================
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================
`default_nettype none

module x16_calypso(
    input CLK12M,
`ifdef USE_CLOCK_50
    input CLOCK_50,
`endif

    output [7:0] LED,
    output [VGA_BITS-1:0] VGA_R,
    output [VGA_BITS-1:0] VGA_G,
    output [VGA_BITS-1:0] VGA_B,
    output VGA_HS,
    output VGA_VS,

    input SPI_SCK,
    inout SPI_DO,
    input SPI_DI,
    input SPI_SS2,
    input SPI_SS3,
    input CONF_DATA0,

`ifndef NO_DIRECT_UPLOAD
    input SPI_SS4,
`endif

`ifdef I2S_AUDIO
    output I2S_BCK,
    output I2S_LRCK,
    output I2S_DATA,
`endif

`ifdef USE_AUDIO_IN
    input AUDIO_IN,
`endif

    output [12:0] SDRAM_A,
    inout [15:0] SDRAM_DQ,
    output SDRAM_DQML,
    output SDRAM_DQMH,
    output SDRAM_nWE,
    output SDRAM_nCAS,
    output SDRAM_nRAS,
    output SDRAM_nCS,
    output [1:0] SDRAM_BA,
    output SDRAM_CLK,
    output SDRAM_CKE

);

`ifdef NO_DIRECT_UPLOAD
localparam bit DIRECT_UPLOAD = 0;
wire SPI_SS4 = 1;
`else
localparam bit DIRECT_UPLOAD = 1;
`endif

`ifdef USE_QSPI
localparam bit QSPI = 1;
assign QDAT = 4'hZ;
`else
localparam bit QSPI = 0;
`endif

`ifdef VGA_8BIT
localparam VGA_BITS = 8;
`else
localparam VGA_BITS = 4;
`endif

`ifdef USE_HDMI
localparam bit HDMI = 1;
assign HDMI_RST = 1'b1;
`else
localparam bit HDMI = 0;
`endif

`ifdef BIG_OSD
localparam bit BIG_OSD = 1;
`define SEP "-;",
`else
localparam bit BIG_OSD = 0;
`define SEP
`endif

assign LED[0] = ~ioctl_download;
`ifdef VERA_TEST
localparam TEST = 1;
assign LED[7:1] = test_leds;
`else
localparam TEST = 0;
assign LED[1] = rom_loaded;
assign LED[2] = sd_ack;
assign LED[7:3] = 5'd0;
`endif

`include "build_id.v"
parameter CONF_STR = {
    "X16;;",
    "F1,ROMBIN,Load ROM;",
    `SEP
    "S0U,IMGVHD,SD Card;",
    `SEP
    "O1,Swap Joysticks,No,Yes;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk100;
wire clk100_sdram;               // 2 ns earlier than clk100
wire clk50;
wire clk25;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk100),
    .c1(clk100_sdram),
    .c2(clk50),
    .c3(clk25),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire ypbpr;

wire [31:0] joy0;
wire [31:0] joy1;
wire [63:0] host_time;

wire key_strobe;
wire key_pressed;
wire key_extended;
wire [7:0] key_code;

wire img_mounted;
wire [63:0] img_size;
wire [31:0] sd_lba;
wire sd_rd;
wire sd_wr;
wire sd_ack;
wire sd_ack_conf;
wire sd_conf;
wire sd_sdhc;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;

wire mouse_strobe;
wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [3:0] mouse_z;
wire [7:0] mouse_flags;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(1),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk25),
    .clk_sd(clk50),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_CLK(SPI_SCK),
    .SPI_MOSI(SPI_DI),
    .SPI_MISO(SPI_DO),

    .conf_str(CONF_STR),
    .status(status),
    .ypbpr(ypbpr),
    .buttons(buttons),
    .rtc(host_time),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_ack_conf(sd_ack_conf),
    .sd_conf(sd_conf),
    .sd_sdhc(sd_sdhc),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_dout_strobe(sd_buff_wr),
    .sd_din(sd_buff_din),
    .img_mounted(img_mounted),
    .img_size(img_size),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .mouse_strobe(mouse_strobe),
    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_z(mouse_z),
    .mouse_flags(mouse_flags),

    .joystick_0(joy0),
    .joystick_1(joy1)
);

wire file_download;
wire file_wr;
wire [7:0] file_index;
wire [7:0] file_data;

data_io data_io(
    .clk_sys(clk25),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
`ifdef NO_DIRECT_UPLOAD
    .SPI_SS4(1'b1),
`else
    .SPI_SS4(SPI_SS4),
`endif
    .SPI_DI(SPI_DI),
    .SPI_DO(SPI_DO),
    .clkref_n(1'b0),

    .ioctl_download(file_download),
    .ioctl_index(file_index),
    .ioctl_wr(file_wr),
    .ioctl_dout(file_data)
);

wire ioctl_download;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire rom_busy;

ioctl_fifo ioctl_fifo(
    .clk(clk25),

    .in_download(file_download),
    .in_wr(file_wr),
    .in_index(file_index),
    .in_data(file_data),

    .busy(rom_busy),
    .out_download(ioctl_download),
    .out_wr(ioctl_wr),
    .out_index(),
    .out_addr(ioctl_addr),
    .out_data(ioctl_dout)
);

// Events as a bit that changes. The io controller does not send any key with the OSD
// open, not even that a key is released: F12 (and App) never get here and the last key is
// released when the OSD opens, or the keyboard would repeat it all the time.
wire osd_open;
wire osd_key = (!key_extended && key_code == 8'h07) || (key_extended && key_code == 8'h2f);
reg [1:0] osd_open_r = 2'b00;
reg key_held = 1'b0;
reg [10:0] ps2_key = 11'd0;
reg [24:0] ps2_mouse = 25'd0;
reg [7:0] ps2_wheel = 8'd0;

always @(posedge clk25) begin
    osd_open_r <= {osd_open_r[0], osd_open};
    if (key_strobe && !osd_key) begin
        ps2_key <= {~ps2_key[10], key_pressed, key_extended, key_code};
        key_held <= key_pressed;
    end else if (osd_open_r[1] && key_held) begin
        ps2_key <= {~ps2_key[10], 1'b0, ps2_key[8:0]};
        key_held <= 1'b0;
    end
    if (mouse_strobe) begin
        ps2_mouse <= {~ps2_mouse[24], mouse_y[7:0], mouse_x[7:0], mouse_flags};
        ps2_wheel <= {{4{mouse_z[3]}}, mouse_z};
    end
end

reg [1:0] reset = 2'b11;
reg rom_loaded = 1'b0;

// The time comes byte by byte, it is good when it stays the same for a while. The last
// byte is $40 if there is a clock. It is set only once after each reset: the clock of the
// X16 goes on alone, and with one each second it would jump when they do not agree
reg [63:0] time_last = 64'd0;
reg [9:0] time_quiet = 10'd0;
reg [64:0] rtc = 65'd0;
reg rtc_set = 1'b0;

always @(posedge clk25) begin
    time_last <= host_time;
    if (host_time != time_last) time_quiet <= 10'd0;
    else if (time_quiet != 10'h3ff) time_quiet <= time_quiet + 10'd1;
    else if (!rtc_set && time_last[63:56] == 8'h40) begin
        rtc <= {~rtc[64], time_last};
        rtc_set <= 1'b1;
    end
    if (reset[1] | ioctl_download | ~rom_loaded) rtc_set <= 1'b0;
end

/////////////////  RESET  /////////////////////////
always @(posedge clk25) reset <= {reset[0], status[0] | buttons[1] | ~pll_locked};

always @(posedge clk25) if (ioctl_wr) rom_loaded <= 1'b1;

///////////////////   CORE   ///////////////////

wire [3:0] red;
wire [3:0] green;
wire [3:0] blue;
wire hsync;
wire vsync;
wire video_de;
wire [6:0] test_leds;
wire signed [15:0] audio_l;
wire signed [15:0] audio_r;
wire swap = status[1];

assign SDRAM_CLK = clk100_sdram;
assign SDRAM_A[12] = 1'b0;

x16_core #(
    .TEST(TEST))
x16_core(
    .clk25(clk25),
    .clk50(clk50),
    .clk100(clk100),
    .reset(reset[1] | (TEST == 0 && !rom_loaded)),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A[11:0]),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_CKE(SDRAM_CKE),
    .sdram_init(~pll_locked),

    .rom_download(ioctl_download),
    .rom_wr(ioctl_wr & (ioctl_addr[24:19] == 6'd0)),
    .rom_addr(ioctl_addr[18:0]),
    .rom_data(ioctl_dout),
    .rom_busy(rom_busy),

    .ps2_key(ps2_key),
    .ps2_mouse(ps2_mouse),
    .ps2_wheel(ps2_wheel),
    .joystick_0(swap ? joy1[11:0] : joy0[11:0]),
    .joystick_1(swap ? joy0[11:0] : joy1[11:0]),
    .rtc(rtc),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_ack_conf(sd_ack_conf),
    .sd_conf(sd_conf),
    .sd_sdhc(sd_sdhc),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .video_r(red),
    .video_g(green),
    .video_b(blue),
    .video_hs(hsync),
    .video_vs(vsync),
    .video_de(video_de),

    .audio_l(audio_l),
    .audio_r(audio_r),

    .test_leds(test_leds),
    .overflow()
);

///////////////////   VIDEO   ///////////////////

// The OSD needs to know where the frame starts
wire vblank;

vblank_gen #(
    .LINE(1600))
vblank_gen(
    .clk(clk50),
    .de(video_de),
    .vblank(vblank)
);

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk50),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(red),
    .G(green),
    .B(blue),
    .HBlank(~video_de),
    .VBlank(vblank),
    .osd_enable(osd_open),
    .HSync(hsync),
    .VSync(vsync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd1),
    .scandoubler_disable(1'b1),
    .no_csync(1'b1),
    .scanlines(2'b00),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk25),
    .clk_rate(32'd25_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_l),
    .right_chan(audio_r)
);
`endif

endmodule
