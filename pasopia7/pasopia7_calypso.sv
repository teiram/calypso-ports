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

module pasopia7_calypso(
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
assign LED[1] = tape_loaded ? deck_motor : tape_motor;
assign LED[2] = disk_motor;
assign LED[3] = tape_underflow; // the SD card was late
assign LED[7:4] = 4'd0;

`include "build_id.v"
localparam CONF_STR = {
    "PASOPIA7;;",
    `SEP
    "O56,Model,Pasopia 7,Pasopia 7 LCD,Pasopia;",
    "O9,Keyboard Symbols,US,Japanese;",
    `SEP
    "S0U,D88,Floppy Drive 1;",
    "S1U,D88,Floppy Drive 2;",
    "S3U,BIN,RAM PAC;",
    `SEP
    "S2U,CASWAV,Tape;",
    "T1,Rewind Tape;",
    "OB,Tape Speed,Fast,Normal;",
    "OC,Tape Shaper,Off,On;",
    "OA,Tape Audio,Off,On;",
    `SEP
    "O78,Display,Color,White,Green,Amber;",
    "O23,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

localparam TAPE_TURBO = 3; // times the original speed

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 57 MHz, 4 times the dot clock
wire clk_sdram_pin; // the same, 2 ns earlier
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram_pin),
    .locked(pll_locked)
);

wire clk_pixel; // 25 MHz

pll_video pll_video(
    .inclk0(CLK12M),
    .c0(clk_pixel),
    .locked()
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joy0;
wire [31:0] joy1;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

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
    .key_extended(key_extended),

    .joystick_0(joy0),
    .joystick_1(joy1)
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

/////////////////  IMAGES  ////////////////////////

wire [31:0] fd_lba;
wire [1:0] fd_rd;
wire [1:0] fd_wr;
wire [7:0] fd_din;
wire fd_ack;
wire [31:0] tape_lba;
wire tape_rd;
wire tape_ack;
wire [31:0] pac_lba;
wire pac_rd;
wire pac_wr;
wire [7:0] pac_din;
wire pac_ack;

sd_mux sd_mux(
    .clk(clk_sys),

    .fd_lba(fd_lba),
    .fd_rd(fd_rd),
    .fd_wr(fd_wr),
    .fd_din(fd_din),
    .fd_ack(fd_ack),

    .tape_lba(tape_lba),
    .tape_rd(tape_rd),
    .tape_ack(tape_ack),

    .pac_lba(pac_lba),
    .pac_rd(pac_rd),
    .pac_wr(pac_wr),
    .pac_din(pac_din),
    .pac_ack(pac_ack),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_din(sd_buff_din),
    .sd_ack(sd_ack)
);

/////////////////  RESET  /////////////////////////

// The computer starts again with another model
reg [1:0] model = 2'd0;
reg [7:0] config_change = 8'd0;

always @(posedge clk_sys) begin
    model <= status[6:5];
    if (model != status[6:5])
        config_change <= 8'hff;
    else if (|config_change)
        config_change <= config_change - 8'd1;
end

wire lcd = model == 2'd1;
wire orig = model == 2'd2;
wire reset = status[0] | buttons[1] | ~pll_locked | |config_change;

/////////////////  MEMORY  ////////////////////////

wire mem_ready;
wire [21:0] video_addr;
wire [15:0] video_dout;
wire ram_rd;
wire ram_wr;
wire [21:0] ram_addr;
wire [15:0] ram_din;
wire [1:0] ram_mask;
wire [15:0] ram_dout;
wire ram_busy;

// the place of PASOPIA7.ROM, .R01 and .R02
wire [22:0] load_base = ioctl_index == 8'd2 ? 23'h040000 : ioctl_index == 8'd1 ? 23'h030000 : 23'h020000;

wire rampac_we;
wire [14:0] rampac_addr;
wire pac_load_wr;
wire [14:0] pac_load_addr;
wire [7:0] pac_load_din;
wire file_rd;
wire [14:0] file_addr;
wire [7:0] file_dout;
wire file_valid;

rampac_file rampac_file(
    .clk(clk_sys),
    .mem_ready(mem_ready),

    .we(rampac_we),
    .addr(rampac_addr),

    .img_mounted(img_mounted[3]),
    .img_size(img_size),
    .sd_lba(pac_lba),
    .sd_rd(pac_rd),
    .sd_wr(pac_wr),
    .sd_ack(pac_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(pac_din),
    .sd_buff_wr(sd_buff_wr),

    .load_wr(pac_load_wr),
    .load_addr(pac_load_addr),
    .load_din(pac_load_din),
    .mem_rd(file_rd),
    .mem_addr(file_addr),
    .mem_dout(file_dout),
    .mem_valid(file_valid)
);

assign SDRAM_CLK = clk_sdram_pin;

sdram sdram(
    .clk(clk_sys),
    .init(~pll_locked),
    .ready(mem_ready),

    .load_wr(ioctl_download ? ioctl_wr & ioctl_index < 8'd3 : pac_load_wr),
    .load_addr(ioctl_download ? load_base + {6'd0, ioctl_addr[16:0]} : {8'h0c, pac_load_addr}),
    .load_din(ioctl_download ? ioctl_dout : pac_load_din),

    .video_addr(video_addr),
    .video_dout(video_dout),

    .cpu_rd(ram_rd),
    .cpu_wr(ram_wr),
    .cpu_addr(ram_addr),
    .cpu_din(ram_din),
    .cpu_mask(ram_mask),
    .cpu_dout(ram_dout),
    .cpu_busy(ram_busy),

    .file_rd(file_rd),
    .file_addr({8'h0c, file_addr}),
    .file_dout(file_dout),
    .file_valid(file_valid),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_CKE(SDRAM_CKE)
);

///////////////////   CORE   ///////////////////

// F12 opens the OSD, and its release does not always come: Scroll Lock is the KANJI key
wire key_osd = ~key_extended & key_code == 8'h07;
wire key_valid = key_strobe & ~key_osd;
// The keyboard sees the change of key_toggle when the code is stable, see the SDC
reg [9:0] key_event = 10'd0;
reg [3:0] key_new = 4'd0;
reg key_toggle = 1'b0;
wire [10:0] ps2_key = {key_toggle, key_event};

always @(posedge clk_sys) begin
    key_new <= {key_new[2:0], key_valid};
    if (key_valid)
        key_event <= {key_pressed, key_extended, key_code == 8'h7e ? 8'h07 : key_code};
    if (key_new[3])
        key_toggle <= ~key_toggle;
end

///////////////////   TAPE   ///////////////////

wire tape_motor;
wire tape_level;
wire tape_loaded;
wire tape_playing;
wire tape_turbo;
wire tape_underflow;
reg old_rewind;

always @(posedge clk_sys)
    old_rewind <= status[1];

// Programs can leave the motor on when they start. The deck stops when nobody reads the tape for half a
// second, or the computer would be fast until the end of it.
localparam TAPE_IDLE = 25'd28_500_000;

wire tape_read;
wire deck_motor = tape_motor & tape_idle != TAPE_IDLE;
reg [24:0] tape_idle = 25'd0;
reg old_motor = 1'b0;

always @(posedge clk_sys) begin
    old_motor <= tape_motor;
    if (tape_read | (tape_motor & ~old_motor))
        tape_idle <= 25'd0;
    else if (tape_idle != TAPE_IDLE)
        tape_idle <= tape_idle + 25'd1;
end

p7_tape #(
    .CLK_HZ(57_000_000),
    .TURBO(TAPE_TURBO),
    .MAX_BPS(150_000))
p7_tape(
    .clk(clk_sys),
    .rewind(status[1] & ~old_rewind),
    .motor(deck_motor),
    .turbo_req(~status[11]),
    .shape(status[12]),

    .img_mounted(img_mounted[2]),
    .img_size(img_size),
    .sd_lba(tape_lba),
    .sd_rd(tape_rd),
    .sd_ack(tape_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_wr(sd_buff_wr),

    .level(tape_level),
    .loaded(tape_loaded),
    .playing(tape_playing),
    .turbo(tape_turbo),
    .ready(),
    .bad(),
    .underflow(tape_underflow),
    .rate(),
    .position(),
    .length(),
    .cas()
);

// without an image, the audio input
reg [2:0] line;

always @(posedge clk_sys)
    line <= {line[1:0], TAPE_SOUND};

wire disk_motor;
wire [15:0] audio;
wire ce_pix;
wire core_hblank;
wire core_vblank;
wire [2:0] color; // G, R, B

pasopia7 #(
    .CLK_MUL(4),
    .TURBO(TAPE_TURBO))
pasopia7(
    .clk_sys(clk_sys),
    .reset(reset),

    .ps2_key(ps2_key),
    .kbd_us(~status[9]),
    .joy0(joy0[5:0]),
    .joy1(joy1[5:0]),

    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr[24:0]),
    .ioctl_dout(ioctl_dout),

    .ce_pix(ce_pix),
    .color(color),
    .HSync(),
    .VSync(),
    .HBlank(core_hblank),
    .VBlank(core_vblank),

    .audio(audio),

    .tape_in(tape_loaded ? tape_level : line[2]),
    .tape_motor(tape_motor),
    .tape_read(tape_read),
    .tape_out(),
    .turbo(tape_turbo),
    .tape_audio(status[10]),

    .lcd(lcd),
    .orig(orig),

    .img_mounted(img_mounted[1:0]),
    .img_size(img_size),
    .sd_lba(fd_lba),
    .sd_rd(fd_rd),
    .sd_wr(fd_wr),
    .sd_ack(fd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(fd_din),
    .sd_buff_wr(sd_buff_wr),
    .disk_motor(disk_motor),

    .rampac_we(rampac_we),
    .rampac_addr(rampac_addr),

    .mem_ready(mem_ready),
    .video_addr(video_addr),
    .video_dout(video_dout),
    .ram_rd(ram_rd),
    .ram_wr(ram_wr),
    .ram_addr(ram_addr),
    .ram_din(ram_din),
    .ram_mask(ram_mask),
    .ram_dout(ram_dout),
    .ram_busy(ram_busy),

    .cpu_addr(),
    .cpu_ce(),
    .cpu_m1_n(),
    .dbg_io_wr(),
    .dbg_io_rd(),
    .dbg_io_port(),
    .dbg_io_data(),
    .dbg_op()
);

///////////////////   VIDEO   ///////////////////

// the monitor has its own clock, see vga_lines.sv
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [3:0] red;
wire [3:0] green;
wire [3:0] blue;

vga_lines vga_lines(
    .clk(clk_sys),
    .ce(ce_pix),
    .hblank(core_hblank),
    .vblank(core_vblank),
    .color(color),

    .clk_pixel(clk_pixel),
    .tv(scandoubler_disable),
    .lcd(lcd),
    .display(status[8:7]),
    .scanlines(status[3:2]),

    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .r(red),
    .g(green),
    .b(blue)
);

mist_video #(
    .COLOR_DEPTH(4),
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

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    // the lines come already doubled
    .ce_divider(3'd1),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync | ~scandoubler_disable),
    .scanlines(2'd0),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd57_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
