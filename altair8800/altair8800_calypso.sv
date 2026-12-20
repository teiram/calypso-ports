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

module altair8800_calypso(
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

`ifdef USE_AUDIO_IN
localparam bit USE_AUDIO_IN = 1;
wire TAPE_SOUND=AUDIO_IN;
`else
localparam bit USE_AUDIO_IN = 0;
wire TAPE_SOUND=UART_RX;
`endif

assign LED[0] = ~ioctl_download;
assign LED[1] = |sd_rd | |sd_wr | sd_ack;
assign LED[7:2] = 6'd0;

`include "build_id.v"
localparam CONF_STR = {
    "ALTAIR8800;;",
    `SEP
    "S0U,DSK,Disk 0;",
    "S1U,DSK,Disk 1;",
    "S2U,DSK,Disk 2;",
    "S3U,DSK,Disk 3;",
    "O4,Write Protect,Off,On;",
    "O56,Drive Sounds,On,No Motor,Off;",
    `SEP
    "F1,ROMBIN,Load Program;",
    `SEP
    "O12,Terminal Color,White,Green,Amber,Cyan;",
    "O3,Flashing Cursor,No,Yes;",
    "O7,Display,Panel and terminal,Terminal;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 36 MHz
wire clk_mem; // 72 MHz
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_mem),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire no_csync;

wire [31:0] sd_lba;
wire [3:0] sd_rd;
wire [3:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [3:0] img_mounted;
wire [63:0] img_size;

wire ypbpr;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(4),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk_sys),
    .clk_sd(clk_sys),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_CLK(SPI_SCK),
    .SPI_MOSI(SPI_DI),
    .SPI_MISO(SPI_DO),

    .conf_str(CONF_STR),
    .status(status),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .buttons(buttons),

    .sd_sdhc(1'b1),
    .sd_conf(1'b0),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_din(sd_buff_din),
    .sd_dout_strobe(sd_buff_wr),

    .img_mounted(img_mounted),
    .img_size(img_size),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended)
);

data_io data_io(
    .clk_sys(clk_sys),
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
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

/////////////////  RESET  /////////////////////////

// The memory keeps its contents
wire reset = status[0] | buttons[1] | ~pll_locked | ioctl_download | ~cleared;

/////////////////  MEMORY  ////////////////////////

// Programs go to address 0
wire loading = ioctl_download & ioctl_index[5:0] == 6'd1 & ~|ioctl_addr[26:16];

// Cleared once, after loading the core
reg [20:0] clear_cnt;
wire cleared = clear_cnt[20];
always @(posedge clk_sys)
    if (~pll_locked)
        clear_cnt <= 21'd0;
    else if (~cleared)
        clear_cnt <= clear_cnt + 21'd1;

wire [15:0] ram_addr;
wire [7:0] ram_din;
wire [15:0] ram_dout;
wire ram_rd;
wire ram_we;

assign SDRAM_CLK = clk_mem;

sdram sdram(
    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_CKE(SDRAM_CKE),

    .init(~pll_locked),
    .clk(clk_mem),

    .wtbt(2'b00),
    .addr({7'd0, ~cleared ? clear_cnt[19:4] : ioctl_download ? ioctl_addr[15:0] : ram_addr}),
    .rd(ram_rd & ~ioctl_download),
    .dout(ram_dout),
    .din({8'd0, ~cleared ? 8'd0 : ioctl_download ? ioctl_dout : ram_din}),
    .we(~cleared ? clear_cnt[3:0] == 4'd2 : ioctl_download ? loading & ioctl_wr : ram_we),
    .ready()
);

///////////////////   CORE   ///////////////////

wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [11:0] rgb;
wire [15:0] audio;

machine machine(
    .clk(clk_sys),
    .por(~pll_locked),
    .reset(reset),

    .ram_addr(ram_addr),
    .ram_rd(ram_rd),
    .ram_we(ram_we),
    .ram_din(ram_din),
    .ram_dout(ram_dout[7:0]),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .terminal_color(status[2:1]),
    .flashing_cursor(status[3]),
    .full_screen(status[7]),

    .write_protect(status[4]),
    .sound_enable(~status[6]),
    .sound_motor(status[6:5] == 2'b00),

    .img_mounted(img_mounted),
    .img_size(img_size[31:0]),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank),
    .rgb(rgb),

    .audio(audio)
);

///////////////////   VIDEO   ///////////////////

// 800 x 600, it does not go through the scandoubler
mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(11),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .R(rgb[11:8]),
    .G(rgb[7:4]),
    .B(rgb[3:0]),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync),
    .VSync(vsync),

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync),
    .scanlines(2'd0),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd36_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
