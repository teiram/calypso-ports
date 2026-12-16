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

module mb6885_calypso(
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
assign LED[1] = tape_playing;
assign LED[7:2] = 6'd0;

`include "build_id.v"
localparam CONF_STR = {
    "MB6885;;",
    `SEP
    "F1,WAVCAS,Load Tape;",
    "T2,Rewind Tape;",
    "O1,Tape Input,File,Line;",
    "O3,Tape Audio,Off,On;",
    `SEP
    "O45,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 48.29 MHz, 8 times the dot clock and 64 times the CPU
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [7:0] ioctl_dout;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(1),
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

    .sd_rd(1'b0),
    .sd_wr(1'b0),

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
    .ioctl_dout(ioctl_dout)
);

/////////////////  RESET  /////////////////////////

wire reset = status[0] | buttons[1] | ~pll_locked;

/////////////////  MEMORY  ////////////////////////

wire [22:0] sdram_addr;
wire [15:0] sdram_dout;
wire [7:0] sdram_din;
wire sdram_rd;
wire sdram_we;

assign SDRAM_CLK = clk_sys;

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
    .clk(clk_sys),

    .wtbt(2'b00),
    .addr(sdram_addr),
    .rd(sdram_rd),
    .dout(sdram_dout),
    .din({8'd0, sdram_din}),
    .we(sdram_we),
    .ready()
);

///////////////////   CORE   ///////////////////

wire [22:0] tape_addr;
wire [7:0] tape_din;
wire tape_rd;
wire tape_wr;
wire tape_slot;
wire tape_data;
wire tape_level;
wire tape_playing;
wire tape_out;
wire motor;

tape tape(
    .clk(clk_sys),
    .reset(reset),

    .download(ioctl_download & ioctl_index[5:0] == 6'd1),
    .wr(ioctl_wr),
    .din(ioctl_dout),

    .rewind(status[2]),
    .motor(motor),
    .use_line(status[1]),
    .line_in(TAPE_SOUND),

    .mem_rd(tape_rd),
    .mem_wr(tape_wr),
    .mem_addr(tape_addr),
    .mem_din(tape_din),
    .mem_dout(sdram_dout[7:0]),
    .mem_slot(tape_slot),

    .playing(tape_playing),
    .level(tape_level),
    .data(tape_data)
);

wire [3:0] kb_column;
wire [7:0] kb_keys;
wire break_key;

keyboard keyboard(
    .clk(clk_sys),
    .reset(reset),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .column(kb_column),
    .keys(kb_keys),
    .break_key(break_key)
);

wire ce_pix;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire red;
wire green;
wire blue;
wire [4:0] dac;

machine machine(
    .clk(clk_sys),
    .reset(reset),
    .ce_pix(ce_pix),

    .sdram_addr(sdram_addr),
    .sdram_rd(sdram_rd),
    .sdram_we(sdram_we),
    .sdram_din(sdram_din),
    .sdram_dout(sdram_dout[7:0]),

    .tape_addr(tape_addr),
    .tape_rd(tape_rd),
    .tape_wr(tape_wr),
    .tape_din(tape_din),
    .tape_slot(tape_slot),
    .tape_data(tape_data),
    .motor(motor),
    .tape_out(tape_out),

    .kb_column(kb_column),
    .kb_keys(kb_keys),
    .break_key(break_key),

    .dac(dac),

    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .r(red),
    .g(green),
    .b(blue)
);

///////////////////   VIDEO   ///////////////////

mist_video #(
    .COLOR_DEPTH(1),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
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

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    .ce_divider(3'd3),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[5:4]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
// SAVE goes out while the motor runs, so that it can be recorded
wire tape_sound = motor & (tape_out ^ (status[3] & tape_level));
wire [15:0] sound = {2'b00, dac, 9'd0} + {3'b000, tape_sound, 12'd0};

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd48_285_714),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(sound),
    .right_chan(sound)
);
`endif

endmodule
