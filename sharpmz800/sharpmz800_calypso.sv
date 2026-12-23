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

module sharpmz800_calypso(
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
assign LED[1] = motor;
assign LED[2] = floppy_motor;
assign LED[7:3] = 5'd0;

`include "build_id.v"
localparam CONF_STR = {
    "MZ800;;",
    `SEP
    "F1,MZFM12MZT,Load Tape;",
    "T1,Rewind Tape;",
    "O23,Tape Input,File,Line,Line Inverted;",
    "O4,Tape Audio,Off,On;",
    `SEP
    "OB,Start Screen,MZ-700,MZ-800;",
    `SEP
    "OA,Quick Disk,Off,On;",
    "S0U,QD,Mount Quick Disk;",
    "S1U,DSKD88D77,Floppy Drive 1;",
    "S2U,DSKD88D77,Floppy Drive 2;",
    "OC,Floppy Speed,Original,Fast;",
    `SEP
    "OD,Picture,Original,Wide;",
    "O56,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 35.5 MHz, 10 times the CPU and 2 times the dot clock
wire clk_sdram; // 71 MHz
wire clk_sdram_pin; // the same, 2 ns earlier
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .c2(clk_sdram_pin),
    .locked(pll_locked)
);

wire clk_pixel; // 27 MHz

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
wire [7:0] ioctl_dout;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [31:0] sd_lba;
wire [2:0] sd_rd;
wire [2:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [2:0] img_mounted;
wire [63:0] img_size;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(3),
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
    .ioctl_dout(ioctl_dout)
);

/////////////////  DISKS  /////////////////////////

wire [31:0] qd_lba;
wire [31:0] fd_lba;
wire qd_rd;
wire qd_wr;
wire qd_ack;
wire [1:0] fd_rd;
wire [1:0] fd_wr;
wire fd_ack;
wire [7:0] qd_din;
wire [7:0] fd_din;
wire floppy_motor;
reg [1:0] floppy_in = 2'd0;

always @(posedge clk_sys) begin
    if (img_mounted[1])
        floppy_in[0] <= |img_size;
    if (img_mounted[2])
        floppy_in[1] <= |img_size;
end

sd_mux sd_mux(
    .clk(clk_sys),
    .qd_lba(qd_lba),
    .qd_rd(qd_rd),
    .qd_wr(qd_wr),
    .qd_din(qd_din),
    .qd_ack(qd_ack),
    .fd_lba(fd_lba),
    .fd_rd(fd_rd),
    .fd_wr(fd_wr),
    .fd_din(fd_din),
    .fd_ack(fd_ack),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_din(sd_buff_din),
    .sd_ack(sd_ack)
);

/////////////////  RESET  /////////////////////////

// The computer starts again when the interface of the Quick Disk is connected
reg qd_on = 1'b0;
reg [7:0] config_change = 8'd0;

always @(posedge clk_sys) begin
    qd_on <= status[10];
    if (qd_on != status[10])
        config_change <= 8'hff;
    else if (|config_change)
        config_change <= config_change - 8'd1;
end

wire reset = status[0] | buttons[1] | ~pll_locked | |config_change;

/////////////////  MEMORY  ////////////////////////

wire [22:0] sdram_addr;
wire [15:0] sdram_dout;
wire [7:0] sdram_din;
wire sdram_rd;
wire sdram_we;
wire sdram_ready;

assign SDRAM_CLK = clk_sdram_pin;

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
    .clk(clk_sdram),

    .wtbt(2'b00),
    .addr(sdram_addr),
    .rd(sdram_rd),
    .dout(sdram_dout),
    .din({8'd0, sdram_din}),
    .we(sdram_we),
    .ready(sdram_ready)
);

wire mem_rd;
wire mem_wr;
wire [15:0] mem_addr;
wire [7:0] mem_din;
wire [7:0] mem_dout;
wire mem_free;
wire tape_rd;
wire [22:0] tape_addr;
wire [7:0] tape_dout;
wire tape_valid;
wire tape_wr;
wire [22:0] tape_waddr;
wire [7:0] tape_din;

memory memory(
    .clk(clk_sys),
    .reset(~pll_locked),

    .cpu_rd(mem_rd),
    .cpu_wr(mem_wr),
    .cpu_addr(mem_addr),
    .cpu_din(mem_din),
    .cpu_dout(mem_dout),

    .free(mem_free),

    .tape_rd(tape_rd),
    .tape_addr(tape_addr),
    .tape_dout(tape_dout),
    .tape_valid(tape_valid),

    .load_wr(tape_wr),
    .load_addr(tape_waddr),
    .load_din(tape_din),

    .sdram_addr(sdram_addr),
    .sdram_din(sdram_din),
    .sdram_dout(sdram_dout[7:0]),
    .sdram_rd(sdram_rd),
    .sdram_we(sdram_we),
    .sdram_ready(sdram_ready)
);

/////////////////  TAPE  //////////////////////////

wire tape_load = ioctl_download & ioctl_index[5:0] == 6'd1;
wire tape_playing;
wire tape_stopped;
wire tape_data;
wire tape_out;
wire motor;
reg [2:0] line;

always @(posedge clk_sys)
    line <= {line[1:0], TAPE_SOUND ^ status[3]};

tape tape(
    .clk(clk_sys),
    .reset(reset),

    .download(tape_load),
    .wr(ioctl_wr),
    .din(ioctl_dout),

    .rewind(status[1]),
    .motor(motor),

    .load_wr(tape_wr),
    .load_addr(tape_waddr),
    .load_din(tape_din),

    .mem_rd(tape_rd),
    .mem_addr(tape_addr),
    .mem_dout(tape_dout),
    .mem_valid(tape_valid),

    .playing(tape_playing),
    .stopped(tape_stopped),
    .data(tape_data)
);

///////////////////   CORE   ///////////////////

wire [3:0] kb_row;
wire [7:0] kb_keys;

// CTRL can be down during a reset, so it does not clear the keys
keyboard keyboard(
    .clk(clk_sys),
    .reset(~pll_locked),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .row(kb_row),
    .keys(kb_keys)
);

wire sound;
wire [13:0] psg;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [3:0] color; // I, G, R, B
wire [10:0] h;
wire [8:0] v;
wire ce_dot;

machine machine(
    .clk(clk_sys),
    .reset(reset),
    .pause(tape_load),
    .mode_switch(status[11]),

    .mem_rd(mem_rd),
    .mem_wr(mem_wr),
    .addr(mem_addr),
    .mem_din(mem_din),
    .mem_dout(mem_dout),
    .mem_free(mem_free),

    .kb_row(kb_row),
    .kb_keys(kb_keys),

    // always with an external recorder
    .play_key(~tape_stopped | |status[3:2] | status[4]),
    .tape_in(status[3:2] == 2'd0 ? tape_data : line[2]),
    .motor(motor),
    .tape_out(tape_out),

    .joy_a({joy0[5:4], joy0[0], joy0[1], joy0[2], joy0[3]}),
    .joy_b({joy1[5:4], joy1[0], joy1[1], joy1[2], joy1[3]}),

    .qd_on(qd_on),
    .qd_mounted(img_mounted[0]),
    .qd_size(img_size),
    .sd_lba(qd_lba),
    .sd_rd(qd_rd),
    .sd_wr(qd_wr),
    .sd_ack(qd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(qd_din),
    .sd_buff_wr(sd_buff_wr),

    .fd_on(|floppy_in),
    .fd_fast(status[12]),
    .fd_mounted(img_mounted[2:1]),
    .fd_size(img_size),
    .fd_lba(fd_lba),
    .fd_rd(fd_rd),
    .fd_wr(fd_wr),
    .fd_ack(fd_ack),
    .fd_buff_din(fd_din),
    .fd_motor(floppy_motor),

    .sound(sound),
    .psg(psg),

    .hs(),
    .vs(),
    .hb(),
    .vb(),
    .color(color),
    .h(h),
    .v(v),
    .ce_dot(ce_dot)
);

///////////////////   VIDEO   ///////////////////

// the monitor has its own clock, see vga_lines.sv
wire [3:0] red;
wire [3:0] green;
wire [3:0] blue;

vga_lines vga_lines(
    .clk(clk_sys),
    .ce(ce_dot),
    .h(h),
    .v(v),
    .color(color),

    .clk_pixel(clk_pixel),
    .tv(scandoubler_disable),
    .wide(status[13]),
    .scanlines(status[6:5]),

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
wire tape_sound = status[4] & motor & (tape_out ^ (tape_playing & tape_data));
wire [15:0] mix = {3'b000, sound, 12'd0} + {3'b000, tape_sound, 12'd0} + {2'b00, psg};

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd35_500_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(mix),
    .right_chan(mix)
);
`endif

endmodule
