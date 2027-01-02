//============================================================================
//  Sage II (Sage Computer Technology), from the core by Shaeon (Carlos Palmero):
//  github.com/rwmist-devel/SageII_MiST
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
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

module sage2_calypso(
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
    "SAGE2;;",
    `SEP
    "S0U,DSK,Drive 0;",
    "S1U,DSK,Drive 1;",
    "O2,Drive Speed,Original,Fast;",
    "O34,Write Protect,Off,0,1,0 and 1;",
    `SEP
    "O56,Memory,512 KB,256 KB,128 KB,1 MB;",
    "O7,CPU,8 MHz,14 MHz;",
    "O8,Start,Floppy Disk,Debugger;",
    "OL,Drives,96 TPI,48 TPI;",
    `SEP
    "O9A,Terminal,TeleVideo 950,VT52 / H19,ANSI;",
    "OBD,Terminal Speed,19200,9600,4800,2400,1200,600,300;",
    "OGI,Monitor,Green,Amber,White,Cyan;",
    "OK,Keyboard,US,Spanish;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 84 MHz
wire clk_cap; // the same, 7.5 ns later: it takes the data of the SDRAM
wire clk_pixel; // 25.2 MHz
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_cap),
    .c2(clk_pixel),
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

user_io_sd #(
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

// The computer waits for its ROM: 8 KB, or 16 the ones of the Sage IV
reg rom_loaded = 1'b0;
reg old_download = 1'b0;
wire rom_download = ioctl_download & ioctl_index == 8'd0;

always @(posedge clk_sys) begin
    old_download <= rom_download;
    if (old_download & ~rom_download)
        rom_loaded <= 1'b1;
end

// More or less memory, and what the ROM only looks at when it starts, starts it again
wire [7:0] at_start = {status[13:11], status[21], status[8], status[6:5], 1'b0};
reg [7:0] setup = 8'd0;
reg [15:0] restart = 16'hffff;

always @(posedge clk_sys) begin
    setup <= at_start;
    if (setup != at_start)
        restart <= 16'hffff;
    else if (restart != 16'd0)
        restart <= restart - 16'd1;
end

reg reset = 1'b1;
always @(posedge clk_sys)
    reset <= status[0] | buttons[1] | ~pll_locked | rom_download | ~rom_loaded | restart != 16'd0;

/////////////////  MEMORY  ////////////////////////

assign SDRAM_CKE = 1'b1;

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

///////////////////   CORE   ///////////////////

wire disk_led;
wire bell;
wire scr_we;
wire [10:0] scr_a;
wire [11:0] scr_d;
wire [11:0] scr_q;
wire [4:0] cur_row;
wire [6:0] cur_col;
wire [1:0] cur_shape;
wire cur_blink;
wire reverse_screen;

// The io controller does not send any key with the OSD open, not even that a key is released:
// all of them are released when it opens
wire osd_open;
reg [2:0] osd_open_r = 3'd0;
always @(posedge clk_sys)
    osd_open_r <= {osd_open_r[1:0], osd_open};

// The switches of the back. A: speed of the terminal (7 is 19200 and 1 is 300), parity, start (2 floppy disk, 3 debugger),
// 96 TPI and test. B: address 7 of the IEEE-488
wire [7:0] switches_a = {1'b1, ~status[21], 1'b1, status[8], 1'b0, 3'd7 - (status[13:11] == 3'd7 ? 3'd0 : status[13:11])};

// The SDRAM of the board is of 8 MB
sage2 #(
    .SDRAM_ROWS(12),
    .SDRAM_COLS(8))
sage2(
    .clk(clk_sys),
    .clk_cap(clk_cap),
    .pll_locked(pll_locked),
    .reset_in(reset),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),

    .opt_ram(status[6:5]),
    .opt_turbo(status[7]),
    .switches_a(switches_a),
    .switches_b(8'h07),
    .opt_kind(status[10:9]),
    .opt_uart(2'd0),
    .opt_fast_disk(status[2]),
    .opt_wprot(status[4:3]),
    .opt_spanish(status[20]),

    .rom_wr(rom_download & ioctl_wr & ioctl_addr < 25'h4000),
    .rom_addr(ioctl_addr[13:0]),
    .rom_din(ioctl_dout),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),
    .release_all(osd_open_r[1]),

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

    // there is no serial port in the board
    .rxd(1'b1),
    .txd(),

    .scr_we(scr_we),
    .scr_a(scr_a),
    .scr_d(scr_d),
    .scr_q(scr_q),
    .cur_row(cur_row),
    .cur_col(cur_col),
    .cur_shape(cur_shape),
    .cur_blink(cur_blink),
    .reverse_screen(reverse_screen),
    .bell(bell),

    .disk_led(disk_led),
    .cpu_led(),

    .dbg_addr(),
    .dbg_rd(),
    .dbg_wr(),
    .dbg_data(),
    .dbg_ds(),
    .dbg_berr(),
    .dbg_char(),
    .dbg_char_data()
);

///////////////////   VIDEO   ///////////////////

// The terminal is the same at 15 and at 31 kHz, but the letters are not: rtl/sage_video.sv makes one or the other
wire [10:0] vga_a;
wire [11:0] vga_q;
wire [5:0] red;
wire [5:0] green;
wire [5:0] blue;
wire hs;
wire vs;
wire hb;
wire vb;

sage_screen vga_screen(
    .clk_a(clk_sys),
    .we(scr_we),
    .a(scr_a),
    .d(scr_d),
    .q(scr_q),
    .clk_b(clk_pixel),
    .b(vga_a),
    .q_b(vga_q)
);

sage_video vga_video(
    .clk(clk_pixel),
    .tv(scandoubler_disable),
    .ram_a(vga_a),
    .ram_q(vga_q),
    .cur_row(cur_row),
    .cur_col(cur_col),
    .cur_shape(cur_shape),
    .cur_blink(cur_blink),
    .reverse_screen(reverse_screen),
    .monitor(status[18:16]),
    .r(red),
    .g(green),
    .b(blue),
    .hs(hs),
    .vs(vs),
    .hb(hb),
    .vb(vb)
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
    .HBlank(hb),
    .VBlank(vb),
    .HSync(hs),
    .VSync(vs),

    .VGA_R(out_r),
    .VGA_G(out_g),
    .VGA_B(out_b),
    .VGA_VS(out_vs),
    .VGA_HS(out_hs),

    // the picture is already of 31 kHz
    .ce_divider(3'd1),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync | ~scandoubler_disable),
    .scanlines(2'd0),
    .ypbpr(ypbpr),
    .osd_enable(osd_open)
);

reg [VGA_BITS-1:0] pin_r;
reg [VGA_BITS-1:0] pin_g;
reg [VGA_BITS-1:0] pin_b;
reg pin_hs;
reg pin_vs;

always @(posedge clk_pixel) begin
    pin_r <= out_r;
    pin_g <= out_g;
    pin_b <= out_b;
    pin_hs <= out_hs;
    pin_vs <= out_vs;
end

assign VGA_R = pin_r;
assign VGA_G = pin_g;
assign VGA_B = pin_b;
assign VGA_HS = pin_hs;
assign VGA_VS = pin_vs;

///////////////////   AUDIO   ///////////////////

// The bell of the terminal: 1 kHz, 0.15 s
reg [15:0] audio = 16'd0;
reg [15:0] tone = 16'd0;
reg [8:0] beep = 9'd0; // half periods that are left
always @(posedge clk_sys) begin
    tone <= tone == 16'd41_999 ? 16'd0 : tone + 16'd1;
    if (bell)
        beep <= 9'd300;
    else if (tone == 16'd41_999 & beep != 9'd0)
        beep <= beep - 9'd1;
    audio <= beep == 9'd0 ? 16'd0 : beep[0] ? 16'd5000 : -16'd5000;
end

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd84_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
