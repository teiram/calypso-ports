//============================================================================
//
//  Triumph-Adler alphatronic P1/P2/P2U port for the Calypso board.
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

module alphatronic_calypso(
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

localparam TOT_DISKS = 2;

`include "build_id.v"
parameter CONF_STR = {
    "ALPHATRON;;",
    "F0,ROMBIN,Load MOS ROM;",
    "F1,ROMBIN,Load Char ROM;",
    "F2,ROMBIN,Load Keyboard ROM;",
    `SEP
    "S0U,IMG,Load Floppy 1;",
    "S1U,IMG,Load Floppy 2;",
    `SEP
    "O45,ROM set,P2 German,P2 Spanish,P2U German;",
    "O23,Scanlines,Off,25%,50%,75%;",
    "-;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire clk_vid;
wire pll_locked;

pll pll(
    .areset(1'b0),
    .inclk0(CLK12M),
    .c0(clk_sys),      // 48 MHz: CPU at 3 MHz (ce /16)
    .c1(SDRAM_CLK),    // 48 MHz
    .c2(clk_vid),      // 25.2 MHz: 12.6 MHz dots, VGA timing after the scandoubler
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

wire [31:0] sd_lba;
wire [TOT_DISKS-1:0] sd_rd;
wire [TOT_DISKS-1:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [TOT_DISKS-1:0] img_mounted;
wire [63:0] img_size;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(TOT_DISKS),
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
    .scandoubler_disable(scandoubler_disable),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .buttons(buttons),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .sd_conf(1'b0),
    .sd_sdhc(1'b1),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_din(sd_buff_din),
    .sd_dout_strobe(sd_buff_wr),

    .img_mounted(img_mounted),
    .img_size(img_size)
);

data_io data_io(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
    .SPI_SS4(SPI_SS4),
    .SPI_DI(SPI_DI),
    .SPI_DO(SPI_DO),
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

reg img_mounted_any;

always @(posedge clk_sys) begin
    if (img_mounted[0] || img_mounted[1]) img_mounted_any <= |img_size;
end

/////////////////  RESET  /////////////////////////

wire sdram_ready;
// the ROM set (MOS and character ROM pair) is taken in reset; changing it resets the machine
wire [1:0] rom_set_osd = (status[5:4] == 2'd3) ? 2'd0 : status[5:4];
reg [1:0] rom_set = 2'd0;
reg [15:0] rom_set_rst_cnt = 16'd0;

always @(posedge clk_sys) begin
    if (rom_set_osd != rom_set) begin
        rom_set <= rom_set_osd;
        rom_set_rst_cnt <= 16'hFFFF;
    end
    else if (rom_set_rst_cnt != 16'd0)
        rom_set_rst_cnt <= rom_set_rst_cnt - 16'd1;
end

// F10 is the EIN key, wired to the CPU reset: the machine stays in reset while it is held
reg ein = 1'b0;

always @(posedge clk_sys) begin
    if (key_strobe && !key_extended && key_code == 8'h09) ein <= key_pressed;
end

wire reset = status[0] | buttons[1] | ioctl_download | ~pll_locked | ~sdram_ready | (rom_set_rst_cnt != 16'd0) | ein;

///////////////////   CORE   ///////////////////

wire ram_req_t;
wire ram_ack_t;
wire ram_we;
wire [16:0] ram_addr;
wire [7:0] ram_din;
wire [7:0] ram_dout;

sdram_adapter #(
    .CLK_HZ(48_000_000))
sdram(
    .clk(clk_sys),
    .init(~pll_locked),

    .req_t(ram_req_t),
    .ack_t(ram_ack_t),
    .we(ram_we),
    .addr({6'd0, ram_addr}),
    .din(ram_din),
    .dout(ram_dout),
    .ready(sdram_ready),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_CKE(SDRAM_CKE)
);

wire vram_we;
wire [11:0] vram_addr;
wire [7:0] vram_din;
wire [7:0] vram_dout;
wire [4:0] crt_last_row;
wire [6:0] crt_cur_col;
wire [4:0] crt_cur_row;
wire hsync;
wire vsync;
wire beep;
wire [1:0] motor;

alphatronic_sys #(
    .CLK_HZ(48_000_000))
alphatronic_sys(
    .clk(clk_sys),
    .reset(reset),

    .rom_wr(ioctl_wr && ioctl_index == 8'd0),
    .rom_addr(ioctl_addr[14:0]),
    .rom_din(ioctl_dout),
    .rom_set(rom_set),

    .kbd_rom_wr(ioctl_wr && ioctl_index == 8'd2),
    .kbd_rom_addr(ioctl_addr[9:0]),
    .kbd_rom_din(ioctl_dout),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),
    .motor(motor),

    .ram_req_t(ram_req_t),
    .ram_ack_t(ram_ack_t),
    .ram_we(ram_we),
    .ram_addr(ram_addr),
    .ram_din(ram_din),
    .ram_dout(ram_dout),

    .vram_we(vram_we),
    .vram_addr(vram_addr),
    .vram_din(vram_din),
    .vram_dout(vram_dout),

    .crt_last_row(crt_last_row),
    .crt_cur_col(crt_cur_col),
    .crt_cur_row(crt_cur_row),

    .hsync(hsync),
    .vsync(vsync),

    .beep(beep)
);


/////////////////  VIDEO  /////////////////////////

reg ce_pix;
always @(posedge clk_vid)
    ce_pix <= ~ce_pix;

wire [9:0] hc;
wire [8:0] vc;
wire hblank;
wire vblank;

video_timing video_timing(
    .clk(clk_vid),
    .ce_pix(ce_pix),
    .hc(hc),
    .vc(vc),
    .hblank(hblank),
    .vblank(vblank),
    .hsync(hsync),
    .vsync(vsync)
);

wire pix;

video_gen video_gen(
    .clk_sys(clk_sys),

    .vram_we(vram_we),
    .vram_addr(vram_addr),
    .vram_din(vram_din),
    .vram_dout(vram_dout),

    .crom_wr(ioctl_wr && ioctl_index == 8'd1),
    .crom_addr(ioctl_addr[12:0]),
    .rom_set(rom_set),
    .crom_din(ioctl_dout),

    .crt_last_row(crt_last_row),
    .crt_cur_col(crt_cur_col),
    .crt_cur_row(crt_cur_row),

    .clk_vid(clk_vid),
    .ce_pix(ce_pix),
    .hc(hc),
    .vc(vc),
    .pix(pix)
);

// green screen
wire [3:0] R = 4'd0;
wire [3:0] G = pix ? 4'hF : 4'd0;
wire [3:0] B = 4'd0;

reg [1:0] scanlines;
always @(posedge clk_vid)
    scanlines <= status[3:2];

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .USE_BLANKS(1'b1),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_vid),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(R),
    .G(G),
    .B(B),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync),
    .VSync(vsync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd1),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(scanlines),
    .ypbpr(ypbpr)
);

/////////////////  AUDIO  /////////////////////////

wire audio = beep;

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd48_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan({1'b0, audio, 14'd0}),
    .right_chan({1'b0, audio, 14'd0})
);
`endif

/////////////////  LEDS  //////////////////////////

assign LED[0] = ~ioctl_download;
assign LED[1] = img_mounted_any;
assign LED[3:2] = motor;
assign LED[7:4] = 4'd0;

endmodule
