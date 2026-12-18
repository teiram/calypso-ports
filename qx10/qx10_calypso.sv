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

module qx10_calypso(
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
assign LED[1] = motor;
assign LED[2] = |sd_ack;
assign LED[7:3] = 5'd0;

`include "build_id.v"
localparam CONF_STR = {
    "QX10;;",
    `SEP
    "S0U,DSK,Drive A;",
    "S1U,DSK,Drive B;",
    `SEP
    "O1,Keyboard,ASCII,HASCI;",
    "F0,ROM,Load ROM;",
    "F1,ROMBIN,Load Font;",
    "O6,MultiFont Card,On,Off;",
    `SEP
    "O23,Screen,Green,White,Amber;",
    "O4,Persistence,On,Off;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 32 MHz, 8 times the CPU
wire clk_sdram; // 64 MHz
wire clk_vid; // 25.26 MHz
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .c2(clk_vid),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;


wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire [63:0] host_time;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [31:0] sd_lba;
wire [1:0] sd_rd;
wire [1:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [1:0] img_mounted;
wire [63:0] img_size;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(2),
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
    .buttons(buttons),
    .rtc(host_time),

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

wire hasci = status[1];
wire rom_load = ioctl_download & ioctl_index[5:0] == 6'd0;
reg rom_loaded; // the characters of the MultiFont card
reg reset;
reg [13:0] reset_cnt; // the SDRAM needs 250 us to start

initial reset_cnt = 14'd0;
initial rom_loaded = 1'b0;

always @(posedge clk_sys)
    if (ioctl_wr & rom_load & ioctl_addr[16:0] == 17'h17fff)
        rom_loaded <= 1'b1;

always @(posedge clk_sys) begin
    if (~pll_locked)
        reset_cnt <= 14'd0;
    else if (~&reset_cnt)
        reset_cnt <= reset_cnt + 14'd1;
    reset <= status[0] | buttons[1] | rom_load | ~&reset_cnt;
end

/////////////////  MEMORY  ////////////////////////

wire mem_rd;
wire mem_wr;
wire [22:0] mem_addr;
wire [7:0] mem_din;
wire [7:0] mem_dout;
wire vid_rd;
wire [22:4] vid_addr;
wire [127:0] vid_dout;
wire vid_valid;
wire multifont_rd;
wire [22:0] multifont_addr;
wire [7:0] multifont_dout;
wire glow_rd;
wire [22:4] glow_raddr;
wire glow_valid;
wire glow_wr;
wire [22:3] glow_waddr;
wire [63:0] glow_din;
wire glow_done;
wire gdc_rd;
wire gdc_wr;
wire [22:1] gdc_addr;
wire [15:0] gdc_din;
wire [15:0] gdc_dout;
wire gdc_done;
wire [15:0] sdram_dq_o;
wire sdram_dq_oe;

assign SDRAM_CLK = clk_sdram;
assign SDRAM_CKE = 1'b1;
assign SDRAM_DQ = sdram_dq_oe ? sdram_dq_o : 16'hzzzz;
assign {SDRAM_DQMH, SDRAM_DQML} = SDRAM_A[12:11];

memory memory(
    .clk(clk_sdram),
    .clk_sys(clk_sys),
    .reset(~pll_locked),

    .cpu_rd(mem_rd),
    .cpu_wr(mem_wr),
    .cpu_addr(mem_addr),
    .cpu_din(mem_din),
    .cpu_dout(mem_dout),

    .graph_rd(vid_rd),
    .graph_addr(vid_addr),
    .graph_dout(vid_dout),
    .graph_valid(vid_valid),

    .glow_rd(glow_rd),
    .glow_raddr(glow_raddr),
    .glow_valid(glow_valid),
    .glow_wr(glow_wr),
    .glow_waddr(glow_waddr),
    .glow_din(glow_din),
    .glow_done(glow_done),

    .font_rd(multifont_rd),
    .font_addr(multifont_addr),
    .font_dout(multifont_dout),
    .load_wr(ioctl_wr & rom_load),
    .load_addr({6'b001010, ioctl_addr[16:0]}),
    .load_din(ioctl_dout),

    .gdc_rd(gdc_rd),
    .gdc_wr(gdc_wr),
    .gdc_addr(gdc_addr),
    .gdc_din(gdc_din),
    .gdc_dout(gdc_dout),
    .gdc_done(gdc_done),

    .sdram_a(SDRAM_A),
    .sdram_ba(SDRAM_BA),
    .sdram_ncs(SDRAM_nCS),
    .sdram_nras(SDRAM_nRAS),
    .sdram_ncas(SDRAM_nCAS),
    .sdram_nwe(SDRAM_nWE),
    .sdram_dq_o(sdram_dq_o),
    .sdram_dq_oe(sdram_dq_oe),
    .sdram_dq_i(SDRAM_DQ)
);

///////////////////   CORE   ///////////////////

wire motor;
wire sound;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [3:0] level;

machine machine(
    .clk(clk_sys),
    .clk_vid(clk_vid),
    .reset(reset),
    .hasci(hasci),
    .fast_disk(1'b0), // for the simulation
    .has_multifont(rom_loaded & ~status[6]),
    .multifont_rd(multifont_rd),
    .multifont_addr(multifont_addr),
    .multifont_dout(multifont_dout),
    .dip(8'he1), // without a terminal, 256 KB of RAM and 128 KB of video RAM
    .host_time(host_time),
    .persistence(~status[4]),

    .font_wr(ioctl_wr & ioctl_index[5:0] == 6'd1 & ioctl_addr[24:12] == 13'd0),
    .font_addr(ioctl_addr[11:0]),
    .font_din(ioctl_dout),

    .mem_rd(mem_rd),
    .mem_wr(mem_wr),
    .mem_addr(mem_addr),
    .mem_din(mem_din),
    .mem_dout(mem_dout),
    .vid_rd(vid_rd),
    .vid_addr(vid_addr),
    .vid_dout(vid_dout),
    .vid_valid(vid_valid),
    .glow_rd(glow_rd),
    .glow_raddr(glow_raddr),
    .glow_valid(glow_valid),
    .glow_wr(glow_wr),
    .glow_waddr(glow_waddr),
    .glow_din(glow_din),
    .glow_done(glow_done),
    .gdc_rd(gdc_rd),
    .gdc_wr(gdc_wr),
    .gdc_addr(gdc_addr),
    .gdc_din(gdc_din),
    .gdc_dout(gdc_dout),
    .gdc_done(gdc_done),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),
    .key_leds(),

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

    .motor(motor),
    .sound(sound),

    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .level(level)
);

///////////////////   VIDEO   ///////////////////

reg [1:0] screen_s;
reg [1:0] screen;
reg hs_d;
reg vs_d;
reg hb_d;
reg vb_d;
reg [11:0] rgb;

always @(posedge clk_vid) begin
    screen_s <= status[3:2];
    screen <= screen_s;
    case (screen)
        2'd1: rgb <= {level - {2'd0, level[3:2]}, level, level};
        2'd2: rgb <= {level, {1'b0, level[3:1]} + {3'd0, level[3] & level[0]}, 4'd0};
        default: rgb <= {4'd0, level, {2'd0, level[3:2]} + {3'd0, level[3]}};
    endcase
    // as many clocks as the color
    {hs_d, vs_d, hb_d, vb_d} <= {hsync, vsync, hblank, vblank};
end

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_vid),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .R(rgb[11:8]),
    .G(rgb[7:4]),
    .B(rgb[3:0]),
    .HBlank(hb_d),
    .VBlank(vb_d),
    .HSync(hs_d),
    .VSync(vs_d),

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(1'b1),
    .scanlines(2'b00),
    .ypbpr(1'b0)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
wire [15:0] audio = {2'b00, sound, 13'd0};

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd32_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
