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

module ql_calypso(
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
assign LED[1] = drive_led; // microdrives, floppies and SD card
assign LED[7:2] = 6'd0;

`include "build_id.v"

// The options start at bit 16: the other QL cores have the same name, and so the same QL.CFG,
// with other things in the low bits
localparam CONF_STR = {
    "QL;;",
    "S1U,IMGFLPDSK,Mount FLP1;",
    "S2U,IMGFLPDSK,Mount FLP2;",
    "S3U,IMGFLPDSK,Mount FLP3;",
    "S0U,WINIMG,Mount QL-SD;",
    `SEP
    "F3,MDV,Load MDV1;",
    "F4,MDV,Load MDV2;",
    "F5,ROM,Load OS ROM;",
    "F1,ROMR01,Load Trump Card ROM;",
    "F6,ROMR06,Load QSound ROM;",
    `SEP
    "P1,Hardware;",
    "P2,Video;",
    "P1OGH,CPU Speed,QL,16 MHz,21 MHz;",
    "P1OIJ,RAM,896K,640K,128K,4096K Gold Card;",
    "P1OK,Trump Card,On,Off;",
    "P1OL,OS Card (CP/M),Off,On;",
    "P1OS,QSound,On,Off;",
    "P1OT,QSound Clock,750 kHz,2 MHz;",
    "P1OUV,QSound Stereo,Mono,ABC,ACB;",
    "P1OM,Protect Floppies,Off,On;",
    "P1ON,MDV Direction,Normal,Reverse;",
    "P1TR,Eject MDV1 and MDV2;",
    "P2OO,Video Mode,PAL,NTSC;",
    "P2OPQ,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk84; // the core and the SDRAM
wire clk84_cap; // clk84 + 7.5 ns, takes the data of the SDRAM
wire clk42; // video output
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk84),
    .c1(clk84_cap),
    .c2(clk42),
    .locked(pll_locked)
);

// SDRAM_CLK is clk84 inverted, from the DDIO register of the pin: the chip takes each
// command and each data half a period after it leaves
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
    .outclock(clk84),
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
wire [1:0] scanlines = status[26:25];

wire [31:0] joy0;
wire [31:0] joy1;
wire [63:0] host_time;

wire key_strobe;
wire key_pressed;
wire key_extended;
wire [7:0] key_code;

wire [3:0] img_mounted;
wire [63:0] img_size;
wire [31:0] sd_lba;
wire [3:0] sd_rd;
wire [3:0] sd_wr;
wire sd_ack;
wire sd_ack_conf;
wire sd_conf;
wire sd_sdhc;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;

wire mouse_strobe;
wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;


user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(4),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk84),
    .clk_sd(clk84),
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
    .rtc(host_time),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_ack_conf(sd_ack_conf),
    .sd_conf(sd_conf),
    .sd_sdhc(sd_sdhc),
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

    .joystick_0(joy0),
    .joystick_1(joy1)
);

wire ioctl_download;
wire ioctl_wr;
wire [7:0] ioctl_index;
wire [26:0] ioctl_addr;
wire [15:0] ioctl_dout;

data_io #(.DOUT_16(1'b1)) data_io(
    .clk_sys(clk84),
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

// Events as a bit that changes. The io controller does not send any key with the OSD
// open, not even that a key is released: F12 (and App) never get here and the last key is
// released when the OSD opens, or the keyboard would repeat it all the time.
wire osd_open;
wire osd_key = (!key_extended && key_code == 8'h07) || (key_extended && key_code == 8'h2f);
reg [1:0] osd_open_r = 2'b00;
reg key_held = 1'b0;
reg [10:0] ps2_key = 11'd0;
reg [24:0] ps2_mouse = 25'd0;

always @(posedge clk84) begin
    osd_open_r <= {osd_open_r[0], osd_open};
    if (key_strobe && !osd_key) begin
        ps2_key <= {~ps2_key[10], key_pressed, key_extended, key_code};
        key_held <= key_pressed;
    end else if (osd_open_r[1] && key_held) begin
        ps2_key <= {~ps2_key[10], 1'b0, ps2_key[8:0]};
        key_held <= 1'b0;
    end
    if (mouse_strobe) begin
        ps2_mouse <= {~ps2_mouse[24], mouse_y[7:0], mouse_x[7:0], mouse_flags};
    end
end

/////////////////  RESET  /////////////////////////

reg [1:0] reset = 2'b11;

always @(posedge clk84)
    reset <= {reset[0], status[0] | buttons[1]};

///////////////////   CORE   ///////////////////

wire video_r;
wire video_g;
wire video_b;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire audio;
wire [7:0] ay_a;
wire [7:0] ay_b;
wire [7:0] ay_c;
wire drive_led;

ql_core ql_core(
    .clk(clk84),
    .clk_cap(clk84_cap),
    .pll_locked(pll_locked),
    .reset_in(reset[1]),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),

    .opt_speed(status[17:16]),
    .opt_ram(status[19:18]),
    .opt_ntsc(status[24]),
    .opt_trump_off(status[20]),
    .opt_oscard(status[21]),
    .opt_wprot(status[22]),
    .opt_qs_off(status[28]),
    .opt_qs_2mhz(status[29]),
    .mdv_reverse(status[23]),
    .mdv_eject(status[27]),

    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr[24:0]),
    .ioctl_dout(ioctl_dout),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_ack_conf(sd_ack_conf),
    .sd_conf(sd_conf),
    .sd_sdhc(sd_sdhc),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .ps2_key(ps2_key),
    .ps2_mouse(ps2_mouse),
    .joy0(joy0[4:0]),
    .joy1(joy1[4:0]),
    .rtc(host_time),

    .video_r(video_r),
    .video_g(video_g),
    .video_b(video_b),
    .video_hs(hsync),
    .video_vs(vsync),
    .video_hb(hblank),
    .video_vb(vblank),
    .audio(audio),
    .qs_active(),
    .ay_a(ay_a),
    .ay_b(ay_b),
    .ay_c(ay_c),
    .led(drive_led)
);

assign SDRAM_CKE = 1'b1;

///////////////////   VIDEO   ///////////////////

// 15.6 kHz, 10.5 MHz pixels: four clocks of clk42 each one
reg [2:0] rgb;
reg hs;
reg vs;
reg hb;
reg vb;
always @(posedge clk84) begin
    rgb <= {video_r, video_g, video_b};
    hs <= ~hsync;
    vs <= ~vsync;
    hb <= hblank;
    vb <= vblank;
end
wire [3:0] red = {4{rgb[2]}};
wire [3:0] green = {4{rgb[1]}};
wire [3:0] blue = {4{rgb[0]}};

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'd5),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk42),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(red),
    .G(green),
    .B(blue),
    .HBlank(hb),
    .VBlank(vb),
    .osd_enable(osd_open),
    .HSync(hs),
    .VSync(vs),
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
    .scanlines(scanlines),
    .rotate(2'b00),
    .blend(1'b0),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

// the speaker (a single bit) and the three channels of the QSound
reg [9:0] ay_l;
reg [9:0] ay_r;
reg [15:0] snd_l;
reg [15:0] snd_r;

always @(posedge clk42) begin
    case (status[31:30])
        2'd1: begin // ABC
            ay_l <= {1'b0, ay_a, 1'b0} + ay_b;
            ay_r <= {1'b0, ay_c, 1'b0} + ay_b;
        end
        2'd2: begin // ACB
            ay_l <= {1'b0, ay_a, 1'b0} + ay_c;
            ay_r <= {1'b0, ay_b, 1'b0} + ay_c;
        end
        default: begin
            ay_l <= {2'b0, ay_a} + ay_b + ay_c;
            ay_r <= {2'b0, ay_a} + ay_b + ay_c;
        end
    endcase
    snd_l <= {1'b0, ay_l, 5'd0} + {2'b00, audio, 13'd0};
    snd_r <= {1'b0, ay_r, 5'd0} + {2'b00, audio, 13'd0};
end

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk42),
    .clk_rate(32'd42_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(snd_l),
    .right_chan(snd_r)
);
`endif

endmodule
