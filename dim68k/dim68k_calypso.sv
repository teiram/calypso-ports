//============================================================================
//  Dimension 68000 (Micro Craft), from the core by Shaeon (Carlos Palmero):
//  github.com/rwmist-devel/Dimension68K_MiST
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

module dim68k_calypso(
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
    "DIM68K;;",
    `SEP
    "S0U,DSK,Drive A;",
    "S1U,DSK,Drive B;",
    "S2U,IMGHDF,Hard Disk;",
    "O2,Drive Speed,Original,Fast;",
    "O34,Write Protect,Off,A,B,A and B;",
    `SEP
    "O56,Memory,512 KB,256 KB,8 MB;",
    "O78,CPU,7.16 MHz,7.16 MHz no waits,14.3 MHz;",
    "O9,Z80 Card,On,Off;",
    "OI,Apple Card,On,Off;",
    `SEP
    "OAC,Monitor,Color,White,Green,Amber,Cyan,Color Blocks;",
    "ODE,Scanlines,Off,25%,50%,75%;",
    "OF,Sync Phase,Half Dot,Normal;",
    "OG,Keyboard,US,Spanish;",
    "OH,Paddles,Normal,Swapped;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire scandoubler_disable;

wire clk_sys; // 85.846 MHz, 6 times the one of the dots
wire clk_cap; // the same, 7.5 ns later: it takes the data of the SDRAM
wire clk_pixel; // 28.615 MHz
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_cap),
    .c2(clk_pixel),
    .locked(pll_locked)
);

wire clk_vga; // 25.549 MHz, 25/28 of clk_pixel: 800 pixels in each line
wire clk_tv; // 28.615 MHz, for the 15 kHz and the modes of 100 columns
wire clk_video; // one of them

// clk_video is stopped while it changes, so that it has no short pulses
wire wide; // a mode of 100 columns
reg [1:0] tv_sync = 2'b00;
reg video_sel = 1'b0; // 1: clk_tv
reg video_ena = 1'b1;
reg [3:0] video_wait = 4'd0;

always @(posedge clk_pixel) begin
    tv_sync <= {tv_sync[0], scandoubler_disable | wide};
    if (video_ena) begin
        video_wait <= 4'd0;
        if (tv_sync[1] != video_sel)
            video_ena <= 1'b0;
    end else begin
        video_wait <= video_wait + 4'd1;
        if (video_wait == 4'd7)
            video_sel <= ~video_sel;
        if (&video_wait)
            video_ena <= 1'b1;
    end
end

pll_video pll_video(
    .inclk0(clk_pixel),
    .c0(clk_vga),
    .c1(clk_tv),
    .locked()
);

cyclone10lp_clkctrl #(
    .clock_type("Global Clock"),
    .ena_register_mode("falling edge"))
video_clock(
    .inclk({clk_tv, clk_vga, 2'b00}),
    .clkselect({1'b1, video_sel}),
    .ena(video_ena),
    .outclk(clk_video)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;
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
wire [31:0] joystick_0;
wire [31:0] joystick_1;
wire [31:0] analog_0;
wire [31:0] analog_1;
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

    .joystick_0(joystick_0),
    .joystick_1(joystick_1),
    .joystick_analog_0(analog_0),
    .joystick_analog_1(analog_1),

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

// More or less memory, or the card, starts it again
reg [3:0] setup = 4'd0;
reg [15:0] restart = 16'hffff;

always @(posedge clk_sys) begin
    setup <= {status[18], status[9], status[6:5]};
    if (setup != {status[18], status[9], status[6:5]})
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
wire speaker;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire pix;
wire color;
wire dot;
wire dot_2;
wire [3:0] nibble;
wire [3:0] nibble_2;

// The io controller does not send any key with the OSD open, not even that a key is released:
// all of them are released when it opens
wire osd_open;
reg [2:0] osd_open_r = 3'd0;
always @(posedge clk_sys)
    osd_open_r <= {osd_open_r[1:0], osd_open};

// Each joystick is two paddles. The stick, or the directions if it does not have one:
// 0 is right in the joysticks of the io controller, 1 left, 2 down and 3 up
function [7:0] axis(input [7:0] stick, input less, input more);
    axis = more ? 8'hff : less ? 8'h00 : {~stick[7], stick[6:0]};
endfunction
wire [31:0] joy_a = status[17] ? joystick_1 : joystick_0;
wire [31:0] joy_b = status[17] ? joystick_0 : joystick_1;
wire [31:0] stick_a = status[17] ? analog_1 : analog_0;
wire [31:0] stick_b = status[17] ? analog_0 : analog_1;
reg [7:0] paddle[4];
always @(posedge clk_sys) begin
    paddle[0] <= axis(stick_a[15:8], joy_a[1], joy_a[0]);
    paddle[1] <= axis(stick_a[7:0], joy_a[3], joy_a[2]);
    paddle[2] <= axis(stick_b[15:8], joy_b[1], joy_b[0]);
    paddle[3] <= axis(stick_b[7:0], joy_b[3], joy_b[2]);
end

dim68k dim68k(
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
    .opt_cpu(status[8:7]),
    .opt_z80(~status[9]),
    .opt_6512(~status[18]),
    .opt_fast_disk(status[2]),
    .opt_wprot(status[4:3]),
    .opt_spanish(status[16]),

    .rom_wr(rom_download & ioctl_wr & ioctl_addr < 25'h3000),
    .rom_addr(ioctl_addr[13:0]),
    .rom_din(ioctl_dout),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),
    .release_all(osd_open_r[1]),

    .paddle(paddle),
    .buttons({joy_b[5:4], joy_a[5:4]}),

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

    .progressive(~scandoubler_disable),
    .pix(pix),
    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .color(color),
    .dot(dot),
    .nibble(nibble),
    .dot_2(dot_2),
    .nibble_2(nibble_2),

    .speaker(speaker),
    .led(disk_led),

    .dbg_addr(),
    .dbg_rd(),
    .dbg_wr(),
    .dbg_data(),
    .dbg_ds()
);

///////////////////   VIDEO   ///////////////////

// A dot, and if it has colour. dim_color.sv makes the picture
wire [4:0] dots_a = {color, 3'd0, dot};
wire [4:0] dots_b = {color, 3'd0, dot_2};

wire hs_31;
wire vs_31;
wire hb_31;
wire vb_31;
wire second;
wire [4:0] dots_31;

// A pixel of the monitor for each dot, see dim_lines.sv
dim_lines dim_lines(
    .clk(clk_pixel),
    .pix(pix),
    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .a(dots_a),
    .b(dots_b),
    .wide(wide),
    .clk_pixel(clk_video),
    .out_hs(hs_31),
    .out_vs(vs_31),
    .out_hb(hb_31),
    .out_vb(vb_31),
    .second(second),
    .out(dots_31)
);

wire hs_15;
wire vs_15;

dim_sync15 sync15(
    .clk(clk_video),
    .pix(pix),
    .hs(hsync),
    .vs(vsync),
    .vb(vblank),
    .composite(~no_csync | ypbpr),
    .out_hs(hs_15),
    .out_vs(vs_15)
);

reg old_pix = 1'b0;
always @(posedge clk_video)
    old_pix <= pix;

wire [5:0] red;
wire [5:0] green;
wire [5:0] blue;
wire hs_p;
wire vs_p;
wire hb_p;
wire vb_p;

dim_color vga_color(
    .clk(clk_video),
    .en(~scandoubler_disable | pix != old_pix),
    .color(scandoubler_disable ? dots_a[4] : dots_31[4]),
    .dot(scandoubler_disable ? dots_a[0] : dots_31[0]),
    .dark(second & ~scandoubler_disable),
    .hs(scandoubler_disable ? hs_15 : hs_31),
    .vs(scandoubler_disable ? vs_15 : vs_31),
    .hb(scandoubler_disable ? hblank : hb_31),
    .vb(scandoubler_disable ? vblank : vb_31),
    .monitor(status[12:10]),
    .scanlines(status[14:13]),
    .rgb({red, green, blue}),
    .out_hs(hs_p),
    .out_vs(vs_p),
    .out_hb(hb_p),
    .out_vb(vb_p)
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
    .clk_sys(clk_video),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .R(red),
    .G(green),
    .B(blue),
    .HBlank(hb_p),
    .VBlank(vb_p),
    .HSync(hs_p),
    .VSync(vs_p),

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

// Sync Phase: at 31 kHz a dot takes only 39.1 ns, and a converter that gets the colours some ns later than the
// sync takes them on the edge between two dots, and the text is blurred. With Half Dot the horizontal sync is
// half a dot later (19.6 ns), and the colours are taken in the middle. At 15 kHz a dot takes two clocks, and half a dot is one.
// It is the default
reg [VGA_BITS-1:0] pin_r;
reg [VGA_BITS-1:0] pin_g;
reg [VGA_BITS-1:0] pin_b;
reg pin_vs;
reg old_hs;
reg half_dot;

always @(posedge clk_video) begin
    pin_r <= out_r;
    pin_g <= out_g;
    pin_b <= out_b;
    pin_vs <= out_vs;
    old_hs <= out_hs;
    half_dot <= ~status[15];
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
    .datain_l(half_dot & scandoubler_disable ? old_hs : out_hs),
    .outclock(clk_video),
    .dataout(VGA_HS),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

///////////////////   AUDIO   ///////////////////

// The speaker, without its constant part
reg [15:0] audio = 16'd0;
reg [13:0] audio_div = 14'd0;
reg [15:0] level = 16'd0; // the average
wire [15:0] cone = speaker ? 16'd8192 : 16'd0;
always @(posedge clk_sys) begin
    audio_div <= audio_div + 14'd1;
    if (audio_div == 14'd0) begin
        if (level < cone)
            level <= level + ((cone - level) >> 6) + 16'd1;
        else if (level > cone)
            level <= level - ((level - cone) >> 6) - 16'd1;
    end
    audio <= cone - level;
end

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd85_846_154),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
