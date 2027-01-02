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

module dkong_calypso(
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

`include "build_id.v"

localparam CONF_STR = {
    "DKONG;;",
    "O2,Rotate Controls,Off,On;",
    "O67,Orientation,Vertical,Clockwise,Anticlockwise;",
    "O1,Rotation filter,Off,On;",
    "O34,Scanlines,Off,25%,50%,75%;",
    "O5,Blending,Off,On;",
    `SEP
    "DIP;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

wire rotate = status[2];
wire [1:0] scanlines = status[4:3];
wire blend = status[5];
wire [1:0] rotate_screen = status[7:6];
wire rotate_filter = status[1];

wire landscape = core_mod[3];

/////////////////  CLOCKS  ////////////////////////
wire pll_locked;
wire clock_24;
wire clock_48;
wire clock_96;
wire sdram_clk;
pll pll(
    .inclk0(CLK12M),
    .c0(clock_96),
    .c1(sdram_clk),
    .c2(clock_48),
    .c3(clock_24),
    .locked(pll_locked)
);

// The clock of the memory 2 ns earlier
assign SDRAM_CLK = sdram_clk;
assign SDRAM_CKE = 1'b1;

wire [31:0] status;
wire [1:0] buttons;
wire [1:0] switches;
wire [31:0] joystick_0;
wire [31:0] joystick_1;
wire scandoublerD;
wire ypbpr;
wire no_csync;
wire [6:0] core_mod;
wire key_strobe;
wire key_pressed;
wire [7:0] key_code;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clock_24),
    .conf_str(CONF_STR),
    .SPI_CLK(SPI_SCK),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_MISO(SPI_DO),
    .SPI_MOSI(SPI_DI),
    .buttons(buttons),
    .switches(switches),
    .scandoubler_disable(scandoublerD),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .core_mod(core_mod),
    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_code(key_code),
    .joystick_0(joystick_0),
    .joystick_1(joystick_1),
    .status(status)
);

wire ioctl_downl;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

data_io data_io(
    .clk_sys(clock_48),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
    .SPI_DI(SPI_DI),
    .ioctl_download(ioctl_downl),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

assign LED[0] = ~ioctl_downl;
assign LED[7:1] = 7'd0;

wire [15:0] main_rom_a;
wire [15:0] main_rom_do;
wire [11:0] sub_rom_a;
wire [15:0] sub_rom_do;
wire [18:0] wav_rom_a;
wire [15:0] wav_rom_do;

reg rom_req = 1'b0;

// The ROMs and the rotated picture share the SDRAM
wire vidin_req;
wire [1:0] vidin_frame;
wire [10:0] vidin_row;
wire [10:0] vidin_col;
wire [15:0] vidin_d;
wire vidin_ack;
wire vidout_req;
wire [1:0] vidout_frame;
wire [10:0] vidout_row;
wire [10:0] vidout_col;
wire [15:0] vidout_d;
wire vidout_ack;

rotate_sdram #(
    .PORTS(3))
rotate_sdram(
    .clk(clock_96),
    .init(~pll_locked),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),

    .dl_active(ioctl_downl),
    .dl_req(rom_req),
    .dl_addr(ioctl_addr[20:0]),
    .dl_data(ioctl_dout),

    .rom_addr({2'b00, wav_rom_a[18:1], 20'h07000 + sub_rom_a[11:1], 6'd0, main_rom_a[14:1]}),
    .rom_dout({wav_rom_do, sub_rom_do, main_rom_do}),

    .vidin_req(vidin_req),
    .vidin_frame(vidin_frame[0]),
    .vidin_row(vidin_row[9:0]),
    .vidin_col(vidin_col[9:0]),
    .vidin_d(vidin_d),
    .vidin_ack(vidin_ack),

    .vidout_req(vidout_req),
    .vidout_frame(vidout_frame[0]),
    .vidout_row(vidout_row[9:0]),
    .vidout_col(vidout_col[9:0]),
    .vidout_d(vidout_d),
    .vidout_ack(vidout_ack)
);

// ROM download controller
always @(posedge clock_48) begin
    reg        ioctl_wr_last = 0;

    ioctl_wr_last <= ioctl_wr;
    if (ioctl_downl) begin
        if (~ioctl_wr_last && ioctl_wr) begin
            rom_req <= ~rom_req;
        end
    end
end

reg reset = 1;
reg rom_loaded = 0;
always @(posedge clock_24) begin
    reg ioctl_downlD;
    ioctl_downlD <= ioctl_downl;
    if (ioctl_downlD & ~ioctl_downl) rom_loaded <= 1;
    reset <= status[0] | buttons[1] | ~rom_loaded;
end

wire [7:0] audio;
wire hs_n;
wire vs_n;
wire hb;
wire vb;
wire [3:0] r;
wire [3:0] g;
wire [3:0] b;

dkong_top dkong(
    .I_CLK_24576M(clock_24),
    .I_RESETn(~reset),
    .I_U1(~m_up),
    .I_D1(~m_down),
    .I_L1(~m_left),
    .I_R1(~m_right),
    .I_J1(~m_fireA),
    .I_U2(~m_up2),
    .I_D2(~m_down2),
    .I_L2(~m_left2),
    .I_R2(~m_right2),
    .I_J2(~m_fire2A),
    .I_S1(~m_one_player),
    .I_S2(~m_two_players),
    .I_C1(~m_coin1),
    .I_DIP_SW(status[15:8]),
    .I_DKJR(core_mod[0]),
    .I_DK3B(core_mod[1]),
    .I_RADARSCP(core_mod[2]),
    .I_PESTPLCE(core_mod[3]),
    .O_SOUND_DAT(audio),
    .O_VGA_R(r),
    .O_VGA_G(g),
    .O_VGA_B(b),
    .O_H_BLANK(hb),
    .O_V_BLANK(vb),
    .O_VGA_H_SYNCn(hs_n),
    .O_VGA_V_SYNCn(vs_n),

    .DL_CLK(clock_48),
    .DL_ADDR(ioctl_addr[15:0]),
    .DL_WR(ioctl_wr && ioctl_addr[23:16] == 0),
    .DL_DATA(ioctl_dout),
    .MAIN_CPU_A(main_rom_a),
    .MAIN_CPU_DO(main_rom_a[0] ? main_rom_do[15:8] : main_rom_do[7:0]),
    .SND_ROM_A(sub_rom_a),
    .SND_ROM_DO(sub_rom_a[0] ? sub_rom_do[15:8] : sub_rom_do[7:0]),
    .WAV_ROM_A(wav_rom_a),
    .WAV_ROM_DO(wav_rom_a[0] ? wav_rom_do[15:8] : wav_rom_do[7:0])
);

///////////////////   VIDEO   ///////////////////
mist_rotate_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD),
    .USE_BLANKS(1'b1))
mist_video(
    .clk_sys(clock_96),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(r),
    .G(g),
    .B(b),
    .HBlank(hb),
    .VBlank(vb),
    .HSync(hs_n),
    .VSync(vs_n),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .rotate({1'b1,rotate}),
    .rotate_screen(rotate_screen),
    .rotate_hfilter(rotate_filter),
    .rotate_vfilter(1'b1),
    .ce_divider(4'd15),
    .blend(blend),
    .scandoubler_disable(scandoublerD),
    .scanlines(scanlines),
    .ypbpr(ypbpr),
    .no_csync(no_csync),

    .vidin_req(vidin_req),
    .vidin_frame(vidin_frame),
    .vidin_row(vidin_row),
    .vidin_col(vidin_col),
    .vidin_d(vidin_d),
    .vidin_ack(vidin_ack),

    .vidout_req(vidout_req),
    .vidout_frame(vidout_frame),
    .vidout_row(vidout_row),
    .vidout_col(vidout_col),
    .vidout_d(vidout_d),
    .vidout_ack(vidout_ack)
);

///////////////////   AUDIO   ///////////////////
`ifdef I2S_AUDIO
i2s i2s (
    .reset(1'b0),
    .clk(clock_48),
    .clk_rate(32'd49_153_846),
    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),
    .left_chan({1'b0, audio, audio[7:1]}),
    .right_chan({1'b0, audio, audio[7:1]})
);
`endif

///////////////////   CONTROLS   ///////////////////
wire m_up, m_down, m_left, m_right, m_fireA, m_fireB, m_fireC, m_fireD, m_fireE, m_fireF;
wire m_up2, m_down2, m_left2, m_right2, m_fire2A, m_fire2B, m_fire2C, m_fire2D, m_fire2E, m_fire2F;
wire m_tilt, m_coin1, m_coin2, m_coin3, m_coin4, m_one_player, m_two_players, m_three_players, m_four_players;

arcade_inputs #(
    .START1(10),
    .START2(12),
    .COIN1(11))
inputs(
    .clk(clock_24),
    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_code(key_code),
    .joystick_0(joystick_0),
    .joystick_1(joystick_1),
    .rotate(rotate),
    .orientation({1'b1, ~landscape ^ |rotate_screen}),
    .joyswap(1'b0),
    .oneplayer(1'b1),
    .controls({m_tilt, m_coin4, m_coin3, m_coin2, m_coin1, m_four_players, m_three_players, m_two_players, m_one_player}),
    .player1({m_fireF, m_fireE, m_fireD, m_fireC, m_fireB, m_fireA, m_up, m_down, m_left, m_right}),
    .player2({m_fire2F, m_fire2E, m_fire2D, m_fire2C, m_fire2B, m_fire2A, m_up2, m_down2, m_left2, m_right2})
);

endmodule
