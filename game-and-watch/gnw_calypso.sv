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

module gnw_calypso(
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

`include "build_id.v"
parameter CONF_STR = {
    "GameNWatch;;",
    "F,BIN,Load Game;",
    `SEP
    "O1,Dither,On,Off;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

localparam CLK_HZ = 85_200_000;

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire clk_vid;
wire clk_sdram;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_vid),
    .c2(clk_sdram),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joy0;
wire [31:0] joy1;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire [63:0] rtc;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(0),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk_sys),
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

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .joystick_0(joy0),
    .joystick_1(joy1),

    .rtc(rtc)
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
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

// keyboard: cursors, space jump, T time, 1/2 game A/B, A alarm, Z/X/C actions
reg [11:0] kbd_joy;
always @(posedge clk_sys) begin
    if (key_strobe) begin
        case ({key_extended, key_code})
            9'h174: kbd_joy[0] <= key_pressed;
            9'h16b: kbd_joy[1] <= key_pressed;
            9'h172: kbd_joy[2] <= key_pressed;
            9'h175: kbd_joy[3] <= key_pressed;
            9'h029: kbd_joy[4] <= key_pressed;
            9'h02c: kbd_joy[5] <= key_pressed;
            9'h016: kbd_joy[6] <= key_pressed;
            9'h01e: kbd_joy[7] <= key_pressed;
            9'h01c: kbd_joy[8] <= key_pressed;
            9'h01a: kbd_joy[9] <= key_pressed;
            9'h022: kbd_joy[10] <= key_pressed;
            9'h021: kbd_joy[11] <= key_pressed;
            default: ;
        endcase
    end
end

// game controls in the order of the generator's key list
wire [15:0] keys = {4'd0, joy0[11:0] | joy1[11:0] | kbd_joy};

/////////////////  RESET  /////////////////////////

reg loaded = 1'b0;
reg old_download;
always @(posedge clk_sys) begin
    old_download <= ioctl_download;
    if (old_download & ~ioctl_download) begin
        loaded <= 1'b1;
    end
end

wire reset = status[0] | buttons[1] | ioctl_download | ~pll_locked | ~loaded;

///////////////////   CORE   ///////////////////

wire [7:0] mcu_id;
wire conf_wr;
wire [6:0] conf_addr;
wire [7:0] conf_data;
wire img_wr;
wire [21:0] img_addr;
wire [15:0] img_data;
wire pal_wr;
wire [7:0] pal_addr;
wire [23:0] pal_data;
wire rom_wr;
wire [11:0] rom_addr;
wire [7:0] rom_data;

gnw_loader gnw_loader(
    .clk(clk_sys),

    .ioctl_download(ioctl_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),

    .mcu_id(mcu_id),

    .conf_wr(conf_wr),
    .conf_addr(conf_addr),
    .conf_data(conf_data),

    .sdram_wr(img_wr),
    .sdram_addr(img_addr),
    .sdram_data(img_data),

    .pal_wr(pal_wr),
    .pal_addr(pal_addr),
    .pal_data(pal_data),

    .rom_wr(rom_wr),
    .rom_addr(rom_addr),
    .rom_data(rom_data)
);

// conf[0] clock location, conf[1..12] two key indices per byte for each S strobe line
reg [7:0] conf[15:0];
always @(posedge clk_sys) begin
    if (conf_wr && conf_addr < 7'd16) begin
        conf[conf_addr[3:0]] <= conf_data;
    end
end

wire [7:0] S;
reg [3:0] joy_conf_addr;
reg [7:0] jc1;
reg [7:0] jc2;

always @(posedge clk_sys) begin
    if (S[0]) joy_conf_addr <= 4'd1;
    else if (S[1]) joy_conf_addr <= 4'd3;
    else if (S[2]) joy_conf_addr <= 4'd5;
    else if (S[3]) joy_conf_addr <= 4'd7;
    else if (S[4]) joy_conf_addr <= 4'd9;
    else if (S[5]) joy_conf_addr <= 4'd11;
    else if (S[6]) joy_conf_addr <= 4'd13;
    jc1 <= conf[joy_conf_addr];
    jc2 <= conf[joy_conf_addr + 4'd1];
end

wire [3:0] K = {keys[jc2[3:0]], keys[jc2[7:4]], keys[jc1[3:0]], keys[jc1[7:4]]};

// Game clock from the io controller's RTC (BCD sec, min, hour, ..., 0x40 in the top byte
// when there is one): set after each reset, when the game first stops between two ticks.
// The RTC bytes arrive one at a time, so a copy is taken once they stay the same.
reg [63:0] rtc_last;
reg [9:0] rtc_quiet;
reg [23:0] rtc_hms;
reg rtc_ok = 1'b0;
reg clock_pending = 1'b0;
wire clock_done;
always @(posedge clk_sys) begin
    rtc_last <= rtc;
    if (rtc != rtc_last)
        rtc_quiet <= 10'd0;
    else if (rtc_quiet != 10'h3ff)
        rtc_quiet <= rtc_quiet + 10'd1;
    else begin
        rtc_hms <= rtc[23:0];
        rtc_ok <= rtc[63:56] == 8'h40;
    end

    if (reset)
        clock_pending <= 1'b1;
    else if (clock_done)
        clock_pending <= 1'b0;
end

wire [1:0] melody;
wire [15:0] seg_a;
wire [15:0] seg_b;
wire seg_s;
wire [3:0] H;

SM510 #(
    .MAIN_CLK(CLK_HZ))
mcu(
    .rst(reset),
    .clk(clk_sys),

    .rom_init(rom_wr),
    .rom_init_addr(rom_addr),
    .rom_init_data(rom_data),

    // the game files give 0x0E as the clock location, but every game uses $14
    .hms_in(rtc_hms),
    .hms_loc(7'h14),
    .write_time(clock_pending & rtc_ok & ~reset),
    .hms_rdy(clock_done),

    .K(K),
    .Beta(1'b1),
    .BA(1'b1),
    .segA(seg_a),
    .segB(seg_b),
    .Bs(seg_s),

    .R(melody),
    .H(H),
    .S(S)
);

/////////////////  MEMORY  ////////////////////////

wire sdram_ready;
wire rd_req;
wire [21:0] rd_addr;
wire rd_valid;
wire [15:0] rd_data;
wire [11:0] sdram_a;

assign SDRAM_A = {1'b0, sdram_a};
assign SDRAM_CLK = clk_sdram;

gnw_sdram #(
    .CLK_HZ(CLK_HZ))
gnw_sdram(
    .clk(clk_sys),
    .init(~pll_locked),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(sdram_a),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_CKE(SDRAM_CKE),

    .ready(sdram_ready),

    .wr_req(img_wr),
    .wr_addr(img_addr),
    .wr_data(img_data),

    .rd_req(rd_req),
    .rd_addr(rd_addr),
    .rd_len(11'd1080),
    .rd_valid(rd_valid),
    .rd_data(rd_data)
);

///////////////////   VIDEO   ///////////////////

wire show = loaded & ~ioctl_download & sdram_ready;

reg [1:0] show_vid;
reg [1:0] dither_vid;
always @(posedge clk_vid) begin
    show_vid <= {show_vid[0], show};
    dither_vid <= {dither_vid[0], ~status[1]};
end

wire frame_tgl;
wire line_tgl;
wire [8:0] line_y;
wire lb_wr;
wire [10:0] lb_addr;
wire [7:0] lb_data;

gnw_line_fetch gnw_line_fetch(
    .clk(clk_sys),
    .enable(show),

    .seg_a_in(seg_a),
    .seg_b_in(seg_b),
    .seg_s_in(seg_s),
    .h_in(H),

    .frame_tgl(frame_tgl),
    .line_tgl(line_tgl),
    .line_y(line_y),

    .rd_req(rd_req),
    .rd_addr(rd_addr),
    .rd_valid(rd_valid),
    .rd_data(rd_data),

    .lb_wr(lb_wr),
    .lb_addr(lb_addr),
    .lb_data(lb_data)
);

wire [7:0] R;
wire [7:0] G;
wire [7:0] B;
wire hsync_n;
wire vsync_n;
wire hblank;
wire vblank;

gnw_video gnw_video(
    .clk_sys(clk_sys),
    .clk_vid(clk_vid),

    .lb_wr(lb_wr),
    .lb_addr(lb_addr),
    .lb_data(lb_data),

    .pal_wr(pal_wr),
    .pal_addr(pal_addr),
    .pal_data(pal_data),

    .enable(show_vid[1]),
    .dither(dither_vid[1] && VGA_BITS == 4),

    .frame_tgl(frame_tgl),
    .line_tgl(line_tgl),
    .line_y(line_y),

    .r(R),
    .g(G),
    .b(B),
    .hsync_n(hsync_n),
    .vsync_n(vsync_n),
    .hblank(hblank),
    .vblank(vblank)
);

mist_video #(
    .COLOR_DEPTH(8),
    .SD_HCNT_WIDTH(11),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_vid),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(R),
    .G(G),
    .B(B),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync_n),
    .VSync(vsync_n),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(1'b1),
    .scanlines(2'b00),
    .ypbpr(1'b0)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
wire [15:0] audio = melody[0] ? 16'h2000 : 16'he000;

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(CLK_HZ),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
