//============================================================================
//  Xerox 820, Xerox 820-II and Big Board, from the core by Shaeon (Carlos
//  Palmero): github.com/rwmist-devel/Xerox820_MiST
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

module x820_calypso(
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
assign LED[1] = disk_led;
assign LED[7:2] = 6'd0;

`include "build_id.v"
localparam CONF_STR = {
    "X820;;",
    `SEP
    "S0U,DSK,Drive A;",
    "S1U,DSK,Drive B;",
    "O2,Drive Speed,Original,Fast;",
    "O3,Write Protect,Off,On;",
    `SEP
    "O45,Computer,Xerox 820,Xerox 820-II,Big Board;",
    "O67,820 Monitor,Xerox 2.0,SmartROM,Plus2;",
    `SEP
    "O89,Monitor,White,Green,Amber,Cyan;",
    "OAB,Scanlines,Off,25%,50%,75%;",
    "OC,Keyboard,US,Spanish;",
    "OE,Sync Phase,Half Dot,Normal;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 42 MHz
wire clk_pixel; // 25.2 MHz, the one of 640x480
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_pixel),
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
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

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
    .scandoubler_disable(scandoubler_disable),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .buttons(buttons),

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

// The computer waits for its ROM
reg rom_loaded = 1'b0;
reg old_download = 1'b0;
wire rom_download = ioctl_download & ioctl_index == 8'd0;

always @(posedge clk_sys) begin
    old_download <= rom_download;
    if (old_download & ~rom_download)
        rom_loaded <= 1'b1;
end

// Another computer or monitor in the menu starts it again, and so does a disk of 5.25" in the drive A
// after one of 8", or the other way: the monitor looks at the type of the drives when it starts
wire [1:0] disk_eight;
reg [4:0] setup = 5'd0;
reg [15:0] restart = 16'hffff;

always @(posedge clk_sys) begin
    setup <= {disk_eight[0], status[7:4]};
    if (setup != {disk_eight[0], status[7:4]})
        restart <= 16'hffff;
    else if (restart != 16'd0)
        restart <= restart - 16'd1;
end

reg reset = 1'b1;
always @(posedge clk_sys)
    reset <= status[0] | buttons[1] | ~pll_locked | rom_download | ~rom_loaded | restart != 16'd0;

/////////////////  MEMORY  ////////////////////////

wire mem_rd;
wire mem_wr;
wire [16:0] mem_addr;
wire [7:0] mem_din;
wire [7:0] mem_dout;
wire load_wr = rom_download & ioctl_wr & ioctl_addr < 25'h8000;

// SDRAM_CLK is clk_sys inverted, from the DDIO register of the pin: the chip
// takes commands and data half a cycle after they leave
altddio_out #(
    .extend_oe_disable("OFF"),
    .invert_output("OFF"),
    .lpm_hint("UNUSED"),
    .lpm_type("altddio_out"),
    .oe_reg("UNREGISTERED"),
    .power_up_high("OFF"),
    .width(1))
sdramclk_ddr(
    .datain_h(1'b0),
    .datain_l(1'b1),
    .outclock(clk_sys),
    .dataout(SDRAM_CLK),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

memory memory(
    .clk(clk_sys),
    .init(~pll_locked),

    .rd(mem_rd),
    .wr(mem_wr),
    .addr(mem_addr),
    .din(mem_din),
    .dout(mem_dout),

    .load_wr(load_wr),
    .load_addr(ioctl_addr[14:0]),
    .load_din(ioctl_dout),

    .SDRAM_A(SDRAM_A),
    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_CKE(SDRAM_CKE)
);

///////////////////   CORE   ///////////////////

wire vram_wr;
wire [11:0] vram_addr;
wire [7:0] vram_din;
wire [7:0] vram_q;
wire [4:0] scroll;
wire alternate;
wire [1:0] attribute;
wire [15:0] audio;
wire disk_led;

// 0: 820, 1: 820-II, 2: Big Board
wire [1:0] model = &status[5:4] ? 2'd0 : status[5:4];

// The io controller does not send any key with the OSD open, not even that a key is released:
// all of them are released when it opens
wire osd_open;
reg [2:0] osd_open_r = 3'd0;
always @(posedge clk_sys)
    osd_open_r <= {osd_open_r[1:0], osd_open};

x820 x820(
    .clk(clk_sys),
    .reset(reset),

    .model(model),
    .rom(status[7:6]),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),
    .release_all(osd_open_r[1]),
    .spanish(status[12]),

    .mem_rd(mem_rd),
    .mem_wr(mem_wr),
    .mem_addr(mem_addr),
    .mem_din(mem_din),
    .mem_dout(mem_dout),

    .vram_wr(vram_wr),
    .vram_addr(vram_addr),
    .vram_din(vram_din),
    .vram_q(vram_q),
    .scroll(scroll),
    .alternate(alternate),
    .attribute(attribute),

    .audio(audio),

    // there is no serial port in the board
    .rxd(2'b11),
    .txd(),

    .fast(status[2]),
    .wprot(status[3]),
    .img_mounted(img_mounted),
    .img_size(img_size[31:0]),
    .disk_eight(disk_eight),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),
    .disk_led(disk_led),

    .cpu_ce(),
    .cpu_addr(),
    .cpu_m1_n(),
    .io_wr_stb(),
    .io_rd_stb(),
    .io_data()
);

///////////////////   VIDEO   ///////////////////

// The picture is made at once for the monitor, see x820_video.sv
wire [5:0] red;
wire [5:0] green;
wire [5:0] blue;
wire hsync;
wire vsync;
wire hblank;
wire vblank;

x820_video video(
    .clk(clk_sys),
    .vram_wr(vram_wr),
    .vram_addr(vram_addr),
    .vram_din(vram_din),
    .vram_q(vram_q),
    .font_wr(load_wr & ioctl_addr[14:13] == 2'b10),
    .font_addr(ioctl_addr[12:0]),
    .font_din(ioctl_dout),
    .scroll(scroll),
    .model(model),
    .alternate(alternate),
    .attribute(attribute),
    .blank(reset),

    .clk_pixel(clk_pixel),
    .tv(scandoubler_disable),
    .composite(scandoubler_disable & (~no_csync | ypbpr)),
    .color(status[9:8]),
    .scanlines(status[11:10]),

    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .r(red),
    .g(green),
    .b(blue)
);

wire [VGA_BITS-1:0] out_r;
wire [VGA_BITS-1:0] out_g;
wire [VGA_BITS-1:0] out_b;
wire out_hs;
wire out_vs;

mist_video #(
    .COLOR_DEPTH(6),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_pixel),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .R(red),
    .G(green),
    .B(blue),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync),
    .VSync(vsync),

    .VGA_R(out_r),
    .VGA_G(out_g),
    .VGA_B(out_b),
    .VGA_VS(out_vs),
    .VGA_HS(out_hs),

    // the lines come already doubled
    .ce_divider(3'd1),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync | ~scandoubler_disable),
    .scanlines(2'd0),
    .ypbpr(ypbpr),
    .osd_enable(osd_open)
);

// Sync Phase: at 31 kHz a dot takes only 39.7 ns, and a converter that gets the colours some ns later than the
// sync takes them on the edge between two dots, and the text is blurred. With Half Dot the horizontal sync is
// half a dot later (19.8 ns), and the colours are taken in the middle.
// It is the default
reg [VGA_BITS-1:0] pin_r;
reg [VGA_BITS-1:0] pin_g;
reg [VGA_BITS-1:0] pin_b;
reg pin_vs;
reg old_hs;
reg half_dot;

always @(posedge clk_pixel) begin
    pin_r <= out_r;
    pin_g <= out_g;
    pin_b <= out_b;
    pin_vs <= out_vs;
    old_hs <= out_hs;
    half_dot <= ~status[14] & ~scandoubler_disable;
end

assign VGA_R = pin_r;
assign VGA_G = pin_g;
assign VGA_B = pin_b;
assign VGA_VS = pin_vs;

altddio_out #(
    .extend_oe_disable("OFF"),
    .invert_output("OFF"),
    .lpm_hint("UNUSED"),
    .lpm_type("altddio_out"),
    .oe_reg("UNREGISTERED"),
    .power_up_high("OFF"),
    .width(1))
hs_ddr(
    .datain_h(half_dot ? old_hs : out_hs),
    .datain_l(out_hs),
    .outclock(clk_pixel),
    .dataout(VGA_HS),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd42_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
