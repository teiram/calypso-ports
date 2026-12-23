//============================================================================
//  Amstrad 6128 Plus, 464 Plus and GX4000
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

module cpcplus_calypso(
    input CLK12M,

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

    output I2S_BCK,
    output I2S_LRCK,
    output I2S_DATA,

    input AUDIO_IN,
    input MCU_AUDIO_IN,
    output MCU_MOTOR_OUT,

    output [11:0] SDRAM_A,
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

localparam VGA_BITS = 4;

`ifdef BIG_OSD
localparam bit BIG_OSD = 1;
`define SEP "-;",
`else
localparam bit BIG_OSD = 0;
`define SEP
`endif

assign LED[0] = ~ioctl_download;
assign LED[1] = fdc_motor;
assign LED[7:2] = 6'd0;

`include "build_id.v"

localparam CONF_STR = {
    "CPCPLUS;;",
    "F1,CPR,Load Cartridge;",
    "S0U,DSK,Mount A:;",
    "S1U,DSK,Mount B:;",
    "F4,CDT,Load Tape;",
    `SEP
    "O45,Model,6128 Plus,464 Plus,GX4000;",
    "O6,FDC,Original,Fast;",
    "O78,Tape Input,CDT file,Line,MCU;",
    "O9,Tape Sound,Off,On;",
    `SEP
    "OAB,Scanlines,Off,25%,50%,75%;",
    "OC,Joysticks Swap,No,Yes;",
    "OD,Right Shift,Backslash,Shift;",
    "OE,Keypad,Numbers,Symbols;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 64 MHz
wire clk_sdram; // 64 MHz, 2 ns earlier, for the hold time of the SDRAM inputs
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .locked(pll_locked)
);

assign SDRAM_CLK = clk_sdram;

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;
wire scandoubler_disable;
wire ypbpr;
wire no_csync;

wire key_strobe;
wire key_pressed;
wire key_extended;
wire [7:0] key_code;
wire [6:0] joy1;
wire [6:0] joy2;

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
    .FEATURES(32'h0 | (BIG_OSD << 13)))
user_io(
    .clk_sys(clk_sys),
    .clk_sd(clk_sys),
    .conf_str(CONF_STR),

    .SPI_CLK(SPI_SCK),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_MOSI(SPI_DI),
    .SPI_MISO(SPI_DO),

    .status(status),
    .buttons(buttons),
    .scandoubler_disable(scandoubler_disable),
    .ypbpr(ypbpr),
    .no_csync(no_csync),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .joystick_0(joy1),
    .joystick_1(joy2),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .sd_conf(1'b0),
    .sd_sdhc(1'b1),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_din(sd_buff_din),
    .sd_dout(sd_buff_dout),
    .sd_dout_strobe(sd_buff_wr)
);

reg key_toggle = 1'b0;
always @(posedge clk_sys) if (key_strobe) key_toggle <= ~key_toggle;

wire raw_download;
wire raw_wr;
wire [7:0] raw_index;
wire [7:0] raw_dout;

data_io data_io(
    .clk_sys(clk_sys),

    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
    .SPI_DI(SPI_DI),

    .clkref_n(1'b0),
    .ioctl_download(raw_download),
    .ioctl_index(raw_index),
    .ioctl_wr(raw_wr),
    .ioctl_dout(raw_dout)
);

wire ioctl_download;
wire ioctl_wr;
wire ioctl_busy;
wire [7:0] ioctl_index;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

ioctl_fifo ioctl_fifo(
    .clk(clk_sys),

    .in_download(raw_download),
    .in_wr(raw_wr),
    .in_index(raw_index),
    .in_data(raw_dout),

    .busy(ioctl_busy),
    .out_download(ioctl_download),
    .out_wr(ioctl_wr),
    .out_index(ioctl_index),
    .out_addr(ioctl_addr),
    .out_data(ioctl_dout)
);

/////////////////  RESET  /////////////////////////

wire reset = status[0] | buttons[1];

///////////////////   CORE   ///////////////////

wire [1:0] model = (status[5:4] == 2'd0) ? 2'd2 : (status[5:4] == 2'd1) ? 2'd3 : 2'd1;
wire fdc_motor;
wire tape_cdt;
wire tape_out;
wire tape_motor;
wire [7:0] audio_l;
wire [7:0] audio_r;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [3:0] red;
wire [3:0] green;
wire [3:0] blue;

reg [1:0] line_in;
always @(posedge clk_sys) line_in <= {line_in[0], status[8] ? MCU_AUDIO_IN : AUDIO_IN};

wire tape_in = (status[8:7] == 2'd0) ? tape_cdt : line_in[1];

assign MCU_MOTOR_OUT = tape_motor;

cpcplus_core cpcplus_core(
    .clk(clk_sys),
    .init(~pll_locked),
    .reset_in(reset),
    .model(model),

    .ioctl_download(ioctl_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_index(ioctl_index),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),
    .ioctl_busy(ioctl_busy),

    .ps2_key({key_toggle, key_pressed, key_extended, key_code}),
    .right_shift_mod(status[13]),
    .keypad_mod(status[14]),
    .joy1(status[12] ? joy2 : joy1),
    .joy2(status[12] ? joy1 : joy2),

    .fdc_fast(status[6]),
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
    .fdc_motor(fdc_motor),

    .tape_in(tape_in),
    .tape_cdt(tape_cdt),
    .tape_out(tape_out),
    .tape_motor(tape_motor),

    .audio_l(audio_l),
    .audio_r(audio_r),

    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank),
    .red(red),
    .green(green),
    .blue(blue),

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

///////////////////   VIDEO   ///////////////////

wire blank = hblank | vblank;

mist_video #(
    .SD_HCNT_WIDTH(10),
    .COLOR_DEPTH(4),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .USE_BLANKS(1),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),

    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .scanlines(status[11:10]),
    .ce_divider(1'b0),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .ypbpr(ypbpr),
    .rotate(2'b00),
    .blend(1'b0),

    .R(blank ? 4'd0 : red),
    .G(blank ? 4'd0 : green),
    .B(blank ? 4'd0 : blue),
    .HSync(~hsync),
    .VSync(~vsync),
    .HBlank(hblank),
    .VBlank(vblank),

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS)
);

///////////////////   AUDIO   ///////////////////

wire [15:0] tape_sound = status[9] ? {2'b00, tape_out, tape_in, 12'd0} : 16'd0;

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd64_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan({2'b00, audio_l, 6'd0} + tape_sound),
    .right_chan({2'b00, audio_r, 6'd0} + tape_sound)
);

endmodule
