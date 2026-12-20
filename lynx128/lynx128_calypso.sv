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

module lynx128_calypso(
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
wire TAPE_SOUND=AUDIO_IN;
`else
localparam bit USE_AUDIO_IN = 0;
wire TAPE_SOUND=UART_RX;
`endif

assign LED[0] = ~ioctl_download;
assign LED[1] = |sd_ack;
assign LED[2] = tape_busy;
assign LED[7:3] = 5'd0;

`include "build_id.v"
parameter CONF_STR = {
    "LYNX128;;",
    "S0U,LDF,Load Disk;",
    "S1U,TZX,Load Tape;",
    "T1,Play Tape;",
    "T2,Stop Tape;",
    `SEP
    "O3,Tape Sound,Off,On;",
    "O45,Scanlines,Off,25%,50%,75%;",
    "O6,Swap Joysticks,Off,On;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_ram;
wire clk_sys;
wire pll_locked;

// SDRAM_CLK is clk_ram 2 ns earlier
pll pll(
    .inclk0(CLK12M),
    .c0(clk_ram),
    .c1(SDRAM_CLK),
    .c2(clk_sys),
    .locked(pll_locked)
);

// 48 MHz: a character each 32 clocks and a T state each 8
reg [4:0] ce = 5'd0;
always @(posedge clk_sys) ce <= ce + 5'd1;

wire pe12m = (ce[1:0] == 2'd1);
wire pe6m = (ce[2:0] == 3'd3);
wire ne6m = (ce[2:0] == 3'd7);
wire pe1m5 = (ce == 5'd15);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire [31:0] joy0;
wire [31:0] joy1;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire ps2_kbd_clk;
wire ps2_kbd_data;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

wire [1:0] sd_rd;
wire [1:0] sd_wr;
wire [1:0] sd_ack;
wire [31:0] disk_lba;
wire [31:0] tape_lba;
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

    .ps2_kbd_clk(ps2_kbd_clk),
    .ps2_kbd_data(ps2_kbd_data),

    .sd_sdhc(1'b1),
    .sd_conf(1'b0),
    .sd_lba(sd_rd[1] ? tape_lba : disk_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack_x(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_din(sd_buff_din),
    .sd_dout_strobe(sd_buff_wr),

    .img_mounted(img_mounted),
    .img_size(img_size),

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

/////////////////  RESET  /////////////////////////

wire rom_download = ioctl_download && (ioctl_index[5:0] == 6'd0);
wire ram_ready;
wire key_reset_n;

reg rom_loaded = 1'b0;
reg reset = 1'b1;
always @(posedge clk_sys) begin
    if (rom_download) rom_loaded <= 1'b1;
    reset <= status[0] | buttons[1] | rom_download | ~rom_loaded | ~ram_ready | ~key_reset_n;
end

/////////////////  MEMORY  ////////////////////////

wire [15:0] rom_addr;
wire rom_rd;
wire [15:0] cpu_addr;
wire [7:0] cpu_din;
wire [7:0] cpu_dout;
wire [2:0] bank_rd;
wire [2:0] bank_wr;
wire [13:0] video_addr;
wire [31:0] video_dout;

lynx_ram lynx_ram(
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
    .clk(clk_ram),
    .ce(ce),
    .ready(ram_ready),

    .cpu_addr(cpu_addr),
    .cpu_din(cpu_din),
    .rom_rd(rom_rd),
    .rom_page(rom_addr[15] ? 2'd3 : rom_addr[14:13]),   // the last one is the disk ROM
    .bank_rd(bank_rd),
    .bank_wr(bank_wr),
    .cpu_dout(cpu_dout),

    .video_addr(video_addr),
    .video_dout(video_dout),

    .load_wr(rom_download & ioctl_wr),
    .load_addr(ioctl_addr[14:0]),
    .load_data(ioctl_dout)
);

///////////////////   KEYBOARD   ///////////////////

wire key_strobe;
wire [7:0] key_code;

ps2k ps2k(
    .clock(clk_sys),
    .ps2Ck(ps2_kbd_clk),
    .ps2D(ps2_kbd_data),
    .strb(key_strobe),
    .code(key_code)
);

wire [3:0] key_row;
wire [7:0] key_col;
wire key_play_n;
wire key_stop_n;
wire key_break_n;

matrix matrix(
    .clock(clk_sys),
    .strb(key_strobe),
    .code(key_code),
    .row(key_row),
    .col(key_col),
    .F9(key_reset_n),
    .play(key_play_n),
    .stop(key_stop_n),
    .\break (key_break_n)
);

// Low when pressed: fire, right, left, down and up
wire [31:0] joy_a = status[6] ? joy0 : joy1;
wire [31:0] joy_b = status[6] ? joy1 : joy0;
wire [7:0] lynx_joy0 = ~{2'b00, joy_a[4], 1'b0, joy_a[0], joy_a[1], joy_a[2], joy_a[3]};
wire [7:0] lynx_joy1 = ~{2'b00, joy_b[4], 1'b0, joy_b[0], joy_b[1], joy_b[2], joy_b[3]};

///////////////////   TAPE   ///////////////////

wire tape_busy;
wire tape_out;
wire tape_motor;

tzx #(
    .TZX_MS(48000))
tzx(
    .clock(clk_sys),
    .ce(1'b1),

    .img_mounted(img_mounted[1]),
    .img_size(img_size[31:0]),
    .sd_lba(tape_lba),
    .sd_rd(sd_rd[1]),
    .sd_ack(sd_ack[1]),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_wr(sd_buff_wr),

    .play(~key_play_n | status[1]),
    .stop(~key_stop_n | status[2]),
    .rewind(~key_stop_n | status[2]),
    .motor(tape_motor),
    .stop48(1'b0),
    .select(1'b0),
    .sel_index(8'd0),

    .tape(tape_out),
    .busy(tape_busy)
);

assign sd_wr[1] = 1'b0;

reg [1:0] tape_in_s;
always @(posedge clk_sys) tape_in_s <= {tape_in_s[0], ~TAPE_SOUND};
wire tape_in = tape_busy ? tape_out : tape_in_s[1];

///////////////////   DISK   ///////////////////

wire [1:0] fdc_addr;
wire [7:0] fdc_din;
wire [7:0] fdc_dout;
wire fdc_rd;
wire fdc_wr;
wire fdc_sel;
wire fdc_side;

reg disk_in = 1'b0;
always @(posedge clk_sys) if (img_mounted[0]) disk_in <= |img_size;

// The images of 800 KB have two sides, the ones of 200 KB only one
wire disk_800k = (img_size[20:0] == 21'd819200);

wd1793 #(
    .EDSK(0),
    .RWMODE(1))
wd1793(
    .clk_sys(clk_sys),
    .ce(pe6m),
    .reset(reset),
    .io_en(1'b1),
    .rd(fdc_rd),
    .wr(fdc_wr),
    .addr(fdc_addr),
    .din(fdc_din),
    .dout(fdc_dout),

    .wp(1'b0),
    .size_code(3'd4),
    .layout(~disk_800k),        // 0: the sides of each track together
    .side(fdc_side),
    .ready(fdc_sel & disk_in),

    .img_mounted(img_mounted[0]),
    .img_mounted_overide(1'b0),
    .img_size(img_size),
    .sd_lba(disk_lba),
    .sd_rd(sd_rd[0]),
    .sd_wr(sd_wr[0]),
    .sd_ack(sd_ack[0]),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .input_active(1'b0),
    .input_addr(20'd0),
    .input_data(8'd0),
    .input_wr(1'b0),
    .buff_din(8'd0)
);

///////////////////   CORE   ///////////////////

wire r;
wire g;
wire b;
wire hsync;
wire vsync;
wire [5:0] sound;

lynx lynx(
    .clock(clk_sys),
    .pe12M(pe12m),
    .ne6M0(ne6m),
    .pe6M0(pe6m),
    .pe1M5(pe1m5),
    .reset(~reset),

    .r(r),
    .g(g),
    .b(b),
    .hsync(hsync),
    .vsync(vsync),
    .sound(sound),

    .row(key_row),
    .col(key_col),
    .\break (key_break_n),
    .joy0(lynx_joy0),
    .joy1(lynx_joy1),

    .mem0A(rom_addr),
    .mem0Q(cpu_dout),
    .mem0R(rom_rd),
    .mem1A(cpu_addr),
    .mem1D(cpu_din),
    .mem1Q(cpu_dout),
    .mem1R(bank_rd[0]),
    .mem1W(bank_wr[0]),
    .mem2A1(video_addr),
    .mem2Q1(video_dout),
    .mem2Q2(cpu_dout),
    .mem2R2(bank_rd[1]),
    .mem2W2(bank_wr[1]),
    .mem4Q(cpu_dout),
    .mem4R(bank_rd[2]),
    .mem4W(bank_wr[2]),

    .tape(tape_in),
    .motor(tape_motor),

    .fdcA(fdc_addr),
    .fdcD(fdc_din),
    .fdcQ(fdc_dout),
    .fdcR(fdc_rd),
    .fdcW(fdc_wr),
    .fdcSel(fdc_sel),
    .fdcSide(fdc_side)
);

///////////////////   VIDEO   ///////////////////

mist_video #(
    .COLOR_DEPTH(1),
    .SD_HCNT_WIDTH(10),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(r),
    .G(g),
    .B(b),
    .HBlank(1'b0),
    .VBlank(1'b0),
    .HSync(~hsync),
    .VSync(~vsync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd3),
    .rotate(2'b00),
    .blend(1'b0),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[5:4]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

wire [15:0] audio = {2'b00, sound, 8'd0} + {4'd0, {12{tape_in & status[3]}}};

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd48_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
