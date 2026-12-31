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

module advantage_calypso(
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
`else
localparam bit USE_AUDIO_IN = 0;
`endif

// LEDs: 1 a disk mounted, 2 motor on, 3 sector read, 4 read error,
// 5 sector write, 6 SD write-back, 7 aux processor running
assign LED[0] = ~ioctl_download;
assign LED[1] = |disk_mounted;
assign LED[2] = motor_led;
assign LED[3] = rd_ok_led;
assign LED[4] = rd_err_led;
assign LED[5] = wr_led;
assign LED[6] = flush_led;
assign LED[7] = aux_led;

`include "build_id.v"
localparam CONF_STR = {
    "ADVANTAGE;;",
    "S0U,DSK,Load Disk 1;",
    "S1U,DSK,Load Disk 2;",
    `SEP
    "F0,ROM,Load Boot ROM;",
    "F1,ROM,Load 8035 ROM;",
    `SEP
    "O23,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire clk_vid;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),      // 48 MHz
    .c1(SDRAM_CLK),    // 48 MHz, 2 ns earlier
    .c2(clk_vid),      // 25.2 MHz: 12.6 MHz dots, VGA timing after the scandoubler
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

// disk images, slot 0 = drive 1 ("S0"), slot 1 = drive 2 ("S1")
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
    .img_size(img_size)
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

wire rom_download = ioctl_download && (ioctl_index[4:0] == 5'd0);
wire arom_download = ioctl_download && (ioctl_index[4:0] == 5'd1);

// per drive, latched when its image is mounted (img_size is valid with img_mounted).
// 358400 bytes = double sided, 179200 = single sided (side 1 folds to side 0)
reg [1:0] disk_mounted = 2'b00;
reg [1:0] two_sided = 2'b00;

always @(posedge clk_sys) begin
    if (img_mounted[0]) begin
        disk_mounted[0] <= (img_size != 64'd0);
        two_sided[0] <= (img_size >= 64'd358400);
    end
    if (img_mounted[1]) begin
        disk_mounted[1] <= (img_size != 64'd0);
        two_sided[1] <= (img_size >= 64'd358400);
    end
end

/////////////////  RESET  /////////////////////////

wire sdram_ready;
wire reset = status[0] | buttons[1] | ioctl_download | ~pll_locked | ~sdram_ready;

/////////////////  Memory  ////////////////////////

wire ram_req_t;
wire ram_ack_t;
wire ram_we;
wire [22:0] ram_addr;
wire [7:0] ram_din;
wire [7:0] ram_dout;

sdram_adapter #(
    .CLK_HZ(48_000_000))
sdram(
    .clk(clk_sys),
    .init(~pll_locked),

    .req_t(ram_req_t),
    .ack_t(ram_ack_t),
    .we(ram_we),
    .addr(ram_addr),
    .din(ram_din),
    .dout(ram_dout),
    .ready(sdram_ready),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_CKE(SDRAM_CKE)
);

///////////////////   CORE   ///////////////////

wire pix;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire ce_pix;
wire audio;
wire motor_led;
wire aux_led;
wire rd_ok_led;
wire rd_err_led;
wire wr_led;
wire flush_led;

advantage_sys #(
    .CLK_HZ(48_000_000))
advantage_sys(
    .clk(clk_sys),
    .clk_vid(clk_vid),
    .reset(reset),

    .rom_wr(rom_download & ioctl_wr),
    .rom_waddr(ioctl_addr[11:0]),
    .rom_wdata(ioctl_dout),
    .arom_wr(arom_download & ioctl_wr),
    .arom_waddr(ioctl_addr[10:0]),
    .arom_wdata(ioctl_dout),

    .ram_req_t(ram_req_t),
    .ram_we(ram_we),
    .ram_addr(ram_addr),
    .ram_din(ram_din),
    .ram_ack_t(ram_ack_t),
    .ram_dout(ram_dout),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .disk_mounted(disk_mounted),
    .mount_pulse(img_mounted),
    .two_sided(two_sided),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_wr(sd_buff_wr),
    .sd_buff_din(sd_buff_din),

    .pix(pix),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank),
    .ce_pix(ce_pix),
    .audio(audio),

    .motor_led(motor_led),
    .aux_led(aux_led),
    .rd_ok_led(rd_ok_led),
    .rd_err_led(rd_err_led),
    .wr_led(wr_led),
    .flush_led(flush_led)
);

///////////////////   VIDEO   ///////////////////

// P31 green phosphor
wire [3:0] R = pix ? 4'd3 : 4'd0;
wire [3:0] G = pix ? 4'd15 : 4'd0;
wire [3:0] B = pix ? 4'd3 : 4'd0;

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .USE_BLANKS(1'b1),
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
    .HSync(hsync),
    .VSync(vsync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd1),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[3:2]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
wire [15:0] audio_out;

speaker speaker(
    .clk(clk_sys),
    .in(audio),
    .out(audio_out)
);

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd48_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_out),
    .right_chan(audio_out)
);
`endif

endmodule
