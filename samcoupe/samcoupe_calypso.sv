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

module samcoupe_calypso(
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

    // MIDI synth of the io controller
    input I2S_MIDI_BCK,
    input I2S_MIDI_LRCK,
    input I2S_MIDI_DATA,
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
assign LED[1] = drive_led; // drives and SD card
assign LED[7:2] = 6'd0;

`include "build_id.v"

localparam CONF_STR = {
    "SAMCOUPE;;",
    "S0U,DSKMGTIMGSAD,Mount Drive 1;",
    "S1U,DSKMGTIMGSAD,Mount Drive 2;",
    "S2U,HDFIMGHDDVHD,Mount Atom Lite;",
    "O4,Drive Write,Prohibit,Allow;",
    `SEP
    "F2,TAPTZX,Load Tape;",
    "T3,Tape Play/Stop;",
    "T7,Tape Rewind;",
    `SEP
    "P1,Hardware;",
    "P2,Sound and Video;",
    "P1O8A,CPU Speed,Normal,6MHz,9.6MHz,12MHz,24MHz;",
    "P1OBC,ZX Mode Speed,Emulated,Full,Real;",
    "P1OF,Internal RAM,512K,256K;",
    "P1O56,External RAM,1MB,2MB,4MB,Off;",
    "P1OI,Right Bay,Drive 2,Atom Lite;",
    "P1OD,Disk Speed,Original,Fast;",
    "P1OJ,Tape Start,Auto,By hand;",
    "P2OE,SID,6581,8580;",
    "P2OGH,DAC 7C-7F,Blue Alpha,SAMVox,Paula,Off;",
    "P2O12,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_mem; // 96 MHz, the SDRAM
wire clk_cap; // clk_mem + 7.5 ns, takes the data of the SDRAM
wire clk_sys; // 48 MHz, the core
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_mem),
    .c1(clk_cap),
    .c2(clk_sys),
    .locked(pll_locked)
);

// SDRAM_CLK is clk_mem inverted, from the DDIO register of the pin
altddio_out #(
    .extend_oe_disable("OFF"),
    .invert_output("OFF"),
    .lpm_type("altddio_out"),
    .oe_reg("UNREGISTERED"),
    .power_up_high("OFF"),
    .width(1))
sdramclk_ddr(
    .datain_h(1'b0),
    .datain_l(1'b1),
    .outclock(clk_mem),
    .dataout(SDRAM_CLK),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire scandoubler_disable;
wire ypbpr;
wire no_csync;
wire [63:0] rtc;

wire [31:0] joystick_0;
wire [31:0] joystick_1;

wire key_strobe;
wire key_pressed;
wire key_extended;
wire [7:0] key_code;

wire mouse_strobe;
wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;

wire [2:0] img_mounted;
wire [63:0] img_size;
wire [31:0] sd_lba;
wire [2:0] sd_rd;
wire [2:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;

wire [7:0] midi_byte;
wire midi_strobe;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(3),
    .SERIAL_CHANNEL(1), // MIDI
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
    .rtc(rtc),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_ack_conf(),
    .sd_conf(1'b0),
    .sd_sdhc(1'b1),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_dout_strobe(sd_buff_wr),
    .sd_din(sd_buff_din),
    .img_mounted(img_mounted),
    .img_size(img_size),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .mouse_strobe(mouse_strobe),
    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),

    .joystick_0(joystick_0),
    .joystick_1(joystick_1),

    .serial_data(midi_byte),
    .serial_strobe(midi_strobe)
);

wire ioctl_download;
wire ioctl_wr;
wire [7:0] ioctl_index;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;

data_io #(.START_ADDR(27'h080000)) data_io(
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

// The core sees the events of the mouse as a bit that changes, and those of the OSD as pulses
reg mouse_toggle = 1'b0;
reg [1:0] old_t = 2'b00;

always @(posedge clk_sys) begin
    old_t <= {status[7], status[3]};
    if (mouse_strobe) mouse_toggle <= ~mouse_toggle;
end

/////////////////  RESET  /////////////////////////

wire reset = status[0] | buttons[1];

///////////////////   CORE   ///////////////////

wire [1:0] R;
wire [1:0] G;
wire [1:0] B;
wire I;
wire HBlank;
wire VBlank;
wire HSync;
wire VSync;
wire [15:0] audio_l;
wire [15:0] audio_r;
wire midi_out;
wire drive_led;

sam_core sam_core(
    .clk_sys(clk_sys),
    .clk_mem(clk_mem),
    .clk_cap(clk_cap),
    .locked(pll_locked),
    .reset_in(reset),

    .opt_speed(status[10:8]),
    .opt_zxspeed(status[12:11]),
    .opt_ext(status[6:5]),
    .opt_256k(status[15]),
    .opt_dac(status[17:16]),
    .opt_atom(status[18]),
    .opt_tape_man(status[19]),
    .tape_play(status[3] & ~old_t[0]),
    .tape_rew(status[7] & ~old_t[1]),
    .opt_wprot(~status[4]),
    .opt_fastdisk(status[13]),
    .opt_sid8580(status[14]),
    .opt_imgd(ioctl_index[7:6] == 2'd2), // IMG, the third extension of the drives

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

    .ioctl_download(ioctl_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr[24:0]),
    .ioctl_dout(ioctl_dout),
    .ioctl_index(ioctl_index[5:0]),

    .img_mounted(img_mounted),
    .img_size(img_size[40:0]),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),
    .ps2_mouse({mouse_toggle, mouse_y[7:0], mouse_x[7:0], mouse_flags}),
    .joystick_0(joystick_0[7:0]),
    .joystick_1(joystick_1[7:0]),

    .R(R),
    .G(G),
    .B(B),
    .I(I),
    .HBlank(HBlank),
    .VBlank(VBlank),
    .HSync(HSync),
    .VSync(VSync),

    .rtc(rtc),
    .midi_out(midi_out),
    .midi_in(1'b1),
    .audio_l(audio_l),
    .audio_r(audio_r),
    .led(drive_led)
);

// The MIDI output goes to the synth of the io controller
serial_packer #(
    .CLK_SYS_HZ(48_000_000))
midi_packer(
    .clock(clk_sys),
    .serial_in(midi_out),

    .serial_out(midi_byte),
    .serial_strobe_out(midi_strobe)
);

///////////////////   VIDEO   ///////////////////

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R({R, R[1], I}),
    .G({G, G[1], I}),
    .B({B, B[1], I}),
    .HBlank(HBlank),
    .VBlank(VBlank),
    .HSync(HSync),
    .VSync(VSync),
    .osd_enable(),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .VGA_HB(),
    .VGA_VB(),
    .VGA_DE(),
    .ce_divider(3'd3),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[2:1]),
    .rotate(2'b00),
    .blend(1'b0),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
wire [15:0] midi_left;
wire [15:0] midi_right;

i2s_decoder midi_decoder(
    .clock(clk_sys),

    .i2s_bck(I2S_MIDI_BCK),
    .i2s_lrck(I2S_MIDI_LRCK),
    .i2s_data(I2S_MIDI_DATA),

    .audio_left(midi_left),
    .audio_right(midi_right)
);

reg [15:0] sound_left;
reg [15:0] sound_right;

always @(posedge clk_sys) begin
    sound_left <= {audio_l[15], audio_l[15:1]} + {midi_left[15], midi_left[15:1]};
    sound_right <= {audio_r[15], audio_r[15:1]} + {midi_right[15], midi_right[15:1]};
end

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd48_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(sound_left),
    .right_chan(sound_right)
);
`endif

endmodule
