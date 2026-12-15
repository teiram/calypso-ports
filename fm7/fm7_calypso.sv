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

module fm7_calypso(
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
wire TAPE_SOUND=1'b0;
`endif

assign LED[0] = ~ioctl_download;
assign LED[1] = |sd_ack;
assign LED[2] = tape_playing;
assign LED[3] = no_rom;
assign LED[7:4] = 4'd0;

`include "build_id.v"
parameter CONF_STR = {
    "FM7;;",
    "F0,ROM,Load ROM;",
    `SEP
    "S0U,D77D88,Mount Disk 1;",
    "S1U,D77D88,Mount Disk 2;",
    "OAC,Disk 1 image,1,2,3,4,5,6,7,8;",
    "ODF,Disk 2 image,1,2,3,4,5,6,7,8;",
    `SEP
    "F1,T77,Load Tape;",
    "T1,Tape Rewind;",
    "O2,Tape Audio,Off,On;",
    "O3,Tape speed,Fast,Normal;",
    `SEP
    "O4,Machine,FM-7,FM-8;",
    "O5,System ROM (FM-7),Japanese,Spanish;",
    "O67,Boot ROM,Disk,Alt,DOS,Empty;",
    "O89,Scanlines,Off,25%,50%,75%;",
    `SEP
    "OG,Swap Joysticks,No,Yes;",
    "OH,Joystick as keys,Off,On;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire clk_ram;
wire clk_sdram;
wire pll_locked;

// 48 MHz, 96 MHz, and 96 MHz shifted for the SDRAM chip
pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_ram),
    .c2(clk_sdram),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;
wire [31:0] joy0;
wire [31:0] joy1;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [31:0] sd_lba [2];
wire [1:0] sd_rd;
wire [1:0] sd_wr;
wire sd_ack_io;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din [2];
wire sd_buff_wr;
wire [1:0] img_mounted;
wire [63:0] img_size;

// one drive at a time on the block interface
reg sd_busy;
reg sd_sel;
wire [1:0] sd_req = sd_rd | sd_wr;
wire [1:0] sd_grant = sd_busy ? (sd_sel ? 2'b10 : 2'b01) : 2'b00;
wire [1:0] sd_ack = sd_ack_io ? sd_grant : 2'b00;
always @(posedge clk_sys)
    if (!sd_busy) begin
        if (sd_req != 2'b00 && !sd_ack_io) begin
            sd_busy <= 1'b1;
            sd_sel <= ~sd_req[0];
        end
    end else if (!sd_req[sd_sel] && !sd_ack_io) begin
        sd_busy <= 1'b0;
    end

reg [7:0] sd_din;
always @(posedge clk_sys)
    sd_din <= sd_buff_din[sd_sel];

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

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .sd_sdhc(1'b1),
    .sd_lba(sd_lba[sd_sel]),
    .sd_rd(sd_rd & sd_grant),
    .sd_wr(sd_wr & sd_grant),
    .sd_ack(sd_ack_io),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_din(sd_din),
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
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

// user_io gives a strobe per key, the keyboard a toggle
reg [10:0] ps2_key;
always @(posedge clk_sys)
    if (key_strobe)
        ps2_key <= {~ps2_key[10], key_pressed, key_extended, key_code};

wire tape_download = ioctl_download && ioctl_index[5:0] == 6'd1;
wire rom_download = ioctl_download && ioctl_index[5:0] == 6'd0;

/////////////////  RESET  /////////////////////////

wire [3:0] machine = status[7:4];
reg [3:0] old_machine;
reg [19:0] reset_cnt = 20'hfffff;
wire reset = reset_cnt != 20'd0;

// a change of machine, ROM set or boot ROM is a change of board
always @(posedge clk_sys) begin
    old_machine <= machine;
    if (status[0] | buttons[1] | rom_download | ~pll_locked | (old_machine != machine))
        reset_cnt <= 20'hfffff;
    else if (reset)
        reset_cnt <= reset_cnt - 20'd1;
end

///////////////////   CORE   ///////////////////

wire [15:0] sd_dq_o;
wire sd_dq_oe;
assign SDRAM_DQ = sd_dq_oe ? sd_dq_o : 16'hZZZZ;
assign SDRAM_CLK = clk_sdram;
assign SDRAM_CKE = 1'b1;
assign SDRAM_A[12] = 1'b0;

wire ce_pix;
wire [2:0] grb;
wire hsync_n;
wire vsync_n;
wire hblank;
wire vblank;
wire signed [15:0] audio;
wire tape_playing;
wire no_rom;
wire [2:0] disk_index [2];
assign disk_index[0] = status[12:10];
assign disk_index[1] = status[15:13];

fm7_sys fm7_sys(
    .clk(clk_sys),
    .clk_ram(clk_ram),
    .locked(pll_locked),
    .reset(reset),

    .sd_a(SDRAM_A[11:0]),
    .sd_ba(SDRAM_BA),
    .sd_dqm({SDRAM_DQMH, SDRAM_DQML}),
    .sd_ncs(SDRAM_nCS),
    .sd_nras(SDRAM_nRAS),
    .sd_ncas(SDRAM_nCAS),
    .sd_nwe(SDRAM_nWE),
    .sd_dq_o(sd_dq_o),
    .sd_dq_oe(sd_dq_oe),
    .sd_dq_i(SDRAM_DQ),

    .fm8(status[4]),
    .romset(status[5]),
    .bootrom_sel(status[7:6]),
    .tape_rewind(status[1]),
    .tape_turbo(~status[3]),
    .tape_audio(status[2]),
    .joykey_en(status[17]),

    .rom_download(rom_download),
    .tape_download(tape_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),

    .ps2_key(ps2_key),
    .joystick_0(status[16] ? joy1[11:0] : joy0[11:0]),
    .joystick_1(status[16] ? joy0[11:0] : joy1[11:0]),

    .img_mounted(img_mounted),
    .img_readonly(1'b0),
    .img_size(img_size),
    .disk_index(disk_index),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .ce_pix(ce_pix),
    .grb(grb),
    .hsync_n(hsync_n),
    .vsync_n(vsync_n),
    .hblank(hblank),
    .vblank(vblank),
    .audio(audio),
    .tape_playing(tape_playing),
    .no_rom(no_rom)
);

///////////////////   VIDEO   ///////////////////

mist_video #(
    .COLOR_DEPTH(1),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    // six clocks per pixel
    .clk_sys(clk_ram),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(grb[1]),
    .G(grb[2]),
    .B(grb[0]),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync_n),
    .VSync(vsync_n),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd5),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[9:8]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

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
