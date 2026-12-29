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

module alto_calypso(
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

assign LED[0] = ~loading;
assign LED[1] = sd_ack;
assign LED[2] = unsaved;
assign LED[7:3] = 5'd0;

`include "build_id.v"
parameter CONF_STR = {
    "Alto;;",
    "S0U,DSK,Disk Drive 0;",
    "S1U,DSK,Disk Drive 1;",
    `SEP
    "O12,Screen,1440x900,1280x1024,1152x864,1600x900;",
    "O34,Border,Gray,White Frame,Black;",
    `SEP
    "O5,Control Store,3K RAM,2K ROM + 1K RAM;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

// 46.96 MHz, 8 clocks for each microinstruction of the Alto, and 53.25 MHz for
// the picture, 2 pixels per clock
wire clk_sys;
wire clk_vid;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(SDRAM_CLK),
    .locked(pll_locked)
);

pll_video pll_video(
    .inclk0(CLK12M),
    .c0(clk_vid),
    .locked()
);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;
wire mouse_strobe;

wire [31:0] sd_lba;
wire [1:0] sd_rd;
wire [1:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_dout;
wire [7:0] sd_din;
wire sd_dout_strobe;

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

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),
    .mouse_strobe(mouse_strobe),

    .sd_sdhc(1'b1),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_dout),
    .sd_din(sd_din),
    .sd_dout_strobe(sd_dout_strobe),

    .img_mounted(img_mounted),
    .img_size(img_size)
);

wire [63:0] keys;
wire key_alt;

alto_keyboard alto_keyboard(
    .clk(clk_sys),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .keys(keys),
    .alt(key_alt)
);

// The Alto counts downwards
wire [8:0] mouse_down = mouse_y == 9'h100 ? 9'h0FF : -mouse_y;

// Alt is the middle button, for the mice without it
reg [2:0] mouse_buttons = 3'd0;
always @(posedge clk_sys)
    if (mouse_strobe) mouse_buttons <= mouse_flags[2:0];

/////////////////  RESET  /////////////////////////

reg [1:0] init_sync = 2'b11;
always @(posedge clk_sys) init_sync <= {init_sync[0], ~pll_locked};
wire init = init_sync[1];
wire reset = status[0] | buttons[1];

///////////////////   CORE   ///////////////////

wire loading;
wire unsaved;
wire [1:0] pixels;
wire [1:0] frame;
wire gray;
wire hsync;
wire vsync;
wire hblank;
wire vblank;

wire [15:0] sdram_dq_out;
wire sdram_dq_oe;
assign SDRAM_DQ = sdram_dq_oe ? sdram_dq_out : 16'hZZZZ;
assign SDRAM_A[12] = 1'b0;
assign SDRAM_DQML = 1'b0;
assign SDRAM_DQMH = 1'b0;
assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;

alto_machine alto_machine(
    .clk(clk_sys),
    .clk_vid(clk_vid),
    .init(init),
    .reset(reset),
    .ram3k(~status[5]),
    .video_mode(status[2:1]),
    .border(status[4:3]),

    // {left, right, middle}
    .keys(keys),
    .mouse_buttons({mouse_buttons[0], mouse_buttons[1], mouse_buttons[2] | key_alt}),
    .mouse_strobe(mouse_strobe),
    .mouse_dx(mouse_x),
    .mouse_dy(mouse_down),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_dout),
    .sd_dout_strobe(sd_dout_strobe),
    .sd_din(sd_din),
    .loading(loading),
    .unsaved(unsaved),

    .pixels(pixels),
    .frame(frame),
    .gray(gray),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank),

    .sd_a(SDRAM_A[11:0]),
    .sd_ba(SDRAM_BA),
    .sd_ras_n(SDRAM_nRAS),
    .sd_cas_n(SDRAM_nCAS),
    .sd_we_n(SDRAM_nWE),
    .sd_dq_out(sdram_dq_out),
    .sd_dq_oe(sdram_dq_oe),
    .sd_dq_in(SDRAM_DQ)
);

///////////////////   VIDEO   ///////////////////

wire [3:0] left;
wire [3:0] right;
wire [3:0] osd_blue;
wire hs;
wire vs;

alto_osd #(
    .BIG_OSD(BIG_OSD))
alto_osd(
    .clk_vid(clk_vid),

    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .pixels(pixels),
    .frame(frame),
    .gray(gray),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank),

    .left(left),
    .right(right),
    .blue(osd_blue),
    .hs(hs),
    .vs(vs)
);

// The left pixel goes out in the first half of the clock
altddio_out #(
    .width(14),
    .intended_device_family("Cyclone 10 LP"),
    .oe_reg("UNREGISTERED"),
    .extend_oe_disable("OFF"),
    .power_up_high("OFF"),
    .lpm_type("altddio_out"))
vga_out(
    .outclock(clk_vid),
    .datain_h({hs, vs, left, left, left | osd_blue}),
    .datain_l({hs, vs, right, right, right | osd_blue}),
    .dataout({VGA_HS, VGA_VS, VGA_R, VGA_G, VGA_B}),
    .oe(1'b1),
    .outclocken(1'b1),
    .aclr(1'b0),
    .aset(1'b0),
    .sclr(1'b0),
    .sset(1'b0),
    .oe_out()
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
// The Alto has no sound
assign I2S_BCK = 1'b0;
assign I2S_LRCK = 1'b0;
assign I2S_DATA = 1'b0;
`endif

endmodule
