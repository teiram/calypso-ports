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

module galaksija_calypso(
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
    output        I2S_BCK,
    output        I2S_LRCK,
    output        I2S_DATA,
`endif

`ifdef USE_AUDIO_IN
    input AUDIO_IN,
`endif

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
`else
localparam bit USE_AUDIO_IN = 0;
`endif

`ifdef USE_MIDI_PINS
localparam bit USE_MIDI_PINS = 1;
`else
localparam bit USE_MIDI_PINS = 0;
`endif

`ifdef DRIVE_N
localparam integer DRIVE_N = `DRIVE_N;
`else
localparam integer DRIVE_N = 1;
`endif

`include "build_id.v"
localparam CONF_STR = {
    "Galaksija;;",
    `SEP
    "F1,TAPGTP,Load Tape;",
    "T6,Rewind Tape;",
    "O4,Tape Audio,Off,On;",
    `SEP
    "O23,Screen Color,White,Green,Amber,Cyan;",
//    "O76,Scanlines,None, 25%, 50%, 75%;", Needs the scandoubler. galaksija_video should output 15khz
    `SEP
    "T5,Break;",
    "T9,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

assign LED[0] = ~ioctl_download;
assign LED[1] = tape_playing;
assign LED[7:2] = 6'd0;

/////////////////  CLOCKS  ////////////////////////

wire sysclk;
wire pll_locked;

// 49.2 MHz, eight times the pixel clock
pll pll(
    .inclk0(CLK12M),
    .c0(sysclk),
    .c1(),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire ypbpr;
wire no_csync;
wire scandoubler_disable;

wire [1:0] buttons;
wire [1:0] switches;
wire [31:0] status;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire ioctl_download;
wire ioctl_wr;
wire [7:0] ioctl_index;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(1),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(sysclk),
    .conf_str(CONF_STR),
    .SPI_CLK(SPI_SCK),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_MISO(SPI_DO),
    .SPI_MOSI(SPI_DI),
    .buttons(buttons),
    .switches(switches),
    .ypbpr(ypbpr),
    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),
    .status(status),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync)
);

data_io data_io(
    .clk_sys(sysclk),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
`ifdef NO_DIRECT_UPLOAD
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

wire reset = ~pll_locked | status[0] | status[9] | buttons[1];

///////////////////   CORE   ///////////////////

wire tape_loaded;
wire tape_playing;
wire tape_n;
wire tape_rd;
wire kbd_rd;

tape_player tape_player(
    .clk(sysclk),
    .rewind(reset | status[6]),

    .download(ioctl_download & ioctl_index[5:0] == 6'd1),
    .wr(ioctl_wr & ioctl_index[5:0] == 6'd1),
    .addr(ioctl_addr),
    .din(ioctl_dout),

    .tape_rd(tape_rd),
    .kbd_rd(kbd_rd),

    .loaded(tape_loaded),
    .playing(tape_playing),
    .tape_n(tape_n)
);

wire [1:0] line_out;
wire video;
wire hsync;
wire vsync;

`ifdef USE_AUDIO_IN
reg [1:0] line_in;
always @(posedge sysclk)
    line_in <= {line_in[0], AUDIO_IN};
`else
wire [1:0] line_in = 2'b11;
`endif

galaksija galaksija(
    .SYS_CLK(sysclk),
    .RESET_IN_n(~reset),
    .KEY_STROBE(key_strobe),
    .KEY_PRESSED(key_pressed),
    .KEY_EXTENDED(key_extended),
    .KEY_CODE(key_code),
    .BREAK(status[5]),

    .VIDEO_DATA(video),
    .VIDEO_HSYNC(hsync),
    .VIDEO_VSYNC(vsync),

    .LINE_IN(tape_loaded ? tape_n : line_in[1]),
    .LINE_OUT(line_out),
    .KBD_RD(kbd_rd),
    .TAPE_RD(tape_rd)
);

///////////////////   VIDEO   ///////////////////

wire hblank;
wire vblank;
wire hsync_out;
wire vsync_out;

video_frame video_frame(
    .clk(sysclk),
    .hsync_n(hsync),
    .vsync_n(vsync),

    .hblank(hblank),
    .vblank(vblank),
    .hsync_out_n(hsync_out),
    .vsync_out_n(vsync_out)
);

reg [17:0] color;
always @(*)
    case (status[3:2])
        2'b00: color = {6'h3F, 6'h3F, 6'h3F}; // white
        2'b01: color = {6'h0D, 6'h3F, 6'h0D}; // green
        2'b10: color = {6'h3F, 6'h33, 6'h00}; // amber
        2'b11: color = {6'h10, 6'h3F, 6'h29}; // cyan
    endcase

wire [17:0] rgb = video ? color : 18'd0;

mist_video #(
    .COLOR_DEPTH(6),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(sysclk),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(rgb[17:12]),
    .G(rgb[11:6]),
    .B(rgb[5:0]),
    .HSync(hsync_out),
    .VSync(vsync_out),
    .HBlank(hblank),
    .VBlank(vblank),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    // two samples per pixel
    .ce_divider(3'd3),
    .ypbpr(ypbpr),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(2'b00),
    .rotate(2'b00),
    .blend(1'b0)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
// Three levels, silent at the middle one
reg signed [15:0] level;
always @(posedge sysclk)
    case (line_out)
        2'b00: level <= -16'sd8192;
        2'b11: level <= 16'sd8192;
        default: level <= (status[4] & ~tape_n) ? 16'sd4096 : 16'sd0;
    endcase

// The pulses are shorter than a sample: low pass at 15 kHz
reg signed [24:0] filter;
always @(posedge sysclk)
    filter <= filter + level - (filter >>> 9);

i2s i2s(
    .reset(1'b0),
    .clk(sysclk),
    .clk_rate(32'd49_200_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(filter[24:9]),
    .right_chan(filter[24:9])
);
`endif

endmodule
