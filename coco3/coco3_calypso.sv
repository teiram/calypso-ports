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

module coco3_calypso(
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

`ifdef VGA_8BIT
localparam VGA_BITS = 8;
`else
localparam VGA_BITS = 4;
`endif

`ifdef BIG_OSD
localparam bit BIG_OSD = 1;
`define SEP "-;",
`else
localparam bit BIG_OSD = 0;
`define SEP
`endif

`include "build_id.v"

// Status bits (upstream bits above 31 moved to free bits below 32):
//  0 reset          1-2 artifact type   3-4 scanlines      6 swap joysticks
//  7-9 turbo speed  10 easter egg       12-13 multi-pak    15 tape stop & rewind
//  16 swap uart     17 tape sound       18 artifact phase  19-20 auto run
//  21 CoCo3 LC      22 cold boot        23 d-pad joystick  24 force turbo
//  25-26 memory     28 mouse joystick   29 debug display
localparam CONF_STR = {
    "COCO3;;",
    "S0U,DSKVHD,SDC Drive 0;",
    "S1U,DSKVHD,SDC Drive 1;",
    "S2U,DSK,Floppy Drive 0;",
    "S3U,DSK,Floppy Drive 1;",
    "OCD,Multi-Pak,Slot 2 CoCo SDC,Slot 3 Cartridge,Slot 4 Disk;",
    "F1,CCC,Load Cartridge;",
    `SEP
    "F2,CAS,Load Cassette;",
    "TF,Stop & Rewind;",
    "OH,Tape Sound,No,Yes;",
    `SEP
    "P1,Video;",
    "P1O34,Scanlines,Off,25%,50%,75%;",
    "P1OL,CoCo3 LC,Yes,No (SG6);",
    "P1O12,Artifact Type,MESS,Simple,None;",
    "P1OI,Artifact Color Set,0,1;",
    "P2,System;",
    "P2OO,Force Turbo,No,Yes;",
    "P2O79,Turbo Speed,CoCo Ctrl,0.89 MHz,1.78 MHz,2.86 MHz,3.58 MHz,7.16 MHz,9.54 MHz;",
    "P2OPQ,Memory Size,512K,1M,2M;",
    "P2OJK,Auto Run,No,DOS,AUTO.BAS;",
    "P2F3,BIN,Load CoCo Font;",
    "P2OT,Debug Display,Off,On;",
    "P3,Controls;",
    "P3O6,Swap Joysticks,Off,On;",
    "P3ON,D-Pad Joystick Emu,No,Yes;",
    "P3OS,Mouse as Right Joystick,Off,On;",
    "-;",
    "TA,Easter Egg;",
    "TM,Cold Boot;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire CLK_114, CLK_57, CLK_28, CLK_14;
wire pll_locked;

pll pll(
    .areset(1'b0),
    .inclk0(CLK12M),
    .c0(CLK_114),
    .c1(CLK_57),
    .c2(CLK_28),
    .c3(CLK_14),
    .c4(SDRAM_CLK),
    .locked(pll_locked)
);

wire clk_sys = CLK_57;

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire [31:0] joy0, joy1;
wire [31:0] joy_analog0, joy_analog1;
wire [63:0] rtc;

wire ps2_kbd_clk, ps2_kbd_data;
wire [8:0] mouse_x, mouse_y;
wire [7:0] mouse_flags;
wire mouse_strobe;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

// SD images: 0/1 CoCo SDC, 2/3 floppy drives 0/1
localparam SD_IMAGES = 4;

wire [31:0] sd_lba;
wire [SD_IMAGES-1:0] sd_rd, sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [SD_IMAGES-1:0] img_mounted;
wire [63:0] img_size;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(SD_IMAGES),
    .PS2DIV(2400),
    .FEATURES(32'h0 | (BIG_OSD << 13)))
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

    .ps2_kbd_clk(ps2_kbd_clk),
    .ps2_kbd_data(ps2_kbd_data),
    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),
    .mouse_strobe(mouse_strobe),

    .sd_sdhc(1'b1),
    .sd_conf(1'b0),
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

    .joystick_0(joy0),
    .joystick_1(joy1),
    .joystick_analog_0(joy_analog0),
    .joystick_analog_1(joy_analog1)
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

/////////////////  OPTIONS  ///////////////////////

wire [1:0] art = status[2:1];
wire [1:0] scanlines = status[4:3];
wire swap_joy = status[6];
wire [2:0] turbo_speed = status[9:7];
wire easter_egg = status[10];
wire [1:0] mpi = status[13:12] + 1'b1;
wire tape_rewind = status[15];
wire rs_swap = status[16];
wire tape_sound = status[17];
wire phase = status[18];
wire [1:0] auto_mode = status[20:19];
wire sg4v6 = status[21];
wire coldboot = status[22];
wire digital_joy = status[23];
wire f_turbo = status[24];
wire [2:0] mem_size = {1'b0, status[26:25]};
wire swap_m_j = status[28];
wire display_debug = status[29];

// cassette write needs a fifth SD image: not available, record is never selected
wire [9:0] switch = {2'b00, art, sg4v6, rs_swap, 1'b0, mpi, 1'b0};

// a Multi-Pak or memory size change runs the automated memory write (cold boot)
reg [1:0] mpi_d;
reg [2:0] mem_size_d;
reg first_chg = 1'b0;
reg cfg_reset = 1'b0;

always @(negedge CLK_14) begin
    mpi_d <= mpi;
    mem_size_d <= mem_size;
    cfg_reset <= 1'b0;
    if (mpi != mpi_d || mem_size != mem_size_d) begin
        if (!first_chg)
            first_chg <= 1'b1;
        else
            cfg_reset <= 1'b1;
    end
end

/////////////////  RESET  /////////////////////////

wire rom_download = ioctl_download && ioctl_index[5:0] == 6'd0;

// SDRAM keeps its contents across core loads, so BASIC starts (warm) on the previous ROM
// image before the new one arrives, and the download reset is then a warm start. A cold
// boot (as from the OSD) 250 ms after the download ends, once the core's reset sequence
// has released RESET_N (143 ms), clears that.
reg rom_download_d;
reg [23:0] dl_cold_cnt = 24'd0;
reg dl_cold = 1'b0;

always @(posedge clk_sys) begin
    rom_download_d <= rom_download;
    dl_cold <= 1'b0;
    if (rom_download_d & ~rom_download)
        dl_cold_cnt <= 24'd14_318_182;
    else if (dl_cold_cnt != 0) begin
        dl_cold_cnt <= dl_cold_cnt - 1'd1;
        dl_cold <= dl_cold_cnt < 24'd16;
    end
end
wire reset = status[0] | buttons[1] | ~pll_locked | rom_download;

wire programmed_reset_n;
wire programmed_ee;
wire amw_ack;

EE_Cold_Bt ee_cold_bt(
    .CLK(CLK_14),
    .RESET(1'b0),
    .Display_EE(easter_egg),
    .Cold_Boot(amw_ack),
    .RESET_to_COCO_N(programmed_reset_n),
    .EE_to_COCO(programmed_ee)
);

/////////////////  INPUT  /////////////////////////

// MiSTer style RTC: bit 64 toggles when the time is (re)sent
reg [63:0] rtc_d;
reg rtc_toggle = 1'b0;

always @(posedge clk_sys) begin
    rtc_d <= rtc;
    if (rtc != rtc_d)
        rtc_toggle <= ~rtc_toggle;
end

// MiSTer style mouse: {toggle, dy, dx, flags}
reg mouse_toggle = 1'b0;
reg [23:0] mouse_data;

always @(posedge clk_sys) begin
    if (mouse_strobe) begin
        mouse_toggle <= ~mouse_toggle;
        mouse_data <= {mouse_y[7:0], mouse_x[7:0], mouse_flags};
    end
end

// analog sticks: user_io has X in 15:8, the core expects X in 7:0 (offset binary)
wire [15:0] ajoy0 = {8'd128 + joy_analog0[7:0], 8'd128 + joy_analog0[15:8]};
wire [15:0] ajoy1 = {8'd128 + joy_analog1[7:0], 8'd128 + joy_analog1[15:8]};

wire [31:0] coco_joy1 = swap_joy ? joy1 : joy0;
wire [31:0] coco_joy2 = swap_joy ? joy0 : joy1;
wire [15:0] coco_ajoy1 = swap_joy ? ajoy1 : ajoy0;
wire [15:0] coco_ajoy2 = swap_joy ? ajoy0 : ajoy1;

/////////////////  SD  ////////////////////////////

wire [31:0] core_sd_lba[7];
wire [5:0] core_sd_blk_cnt[7];
wire [6:0] core_sd_rd, core_sd_wr;
wire [6:0] core_sd_ack;
wire [7:0] core_sd_buff_din[7];

wire [31:0] mux_lba[SD_IMAGES];
wire [7:0] mux_din[SD_IMAGES];
wire [SD_IMAGES-1:0] mux_ack;

// SDC 0/1 -> core channels 0/1, floppy 0/1 -> core channels 2/3; channels 4-6
// (floppy 2/3, cassette write) have no image
assign mux_lba[0] = core_sd_lba[0];
assign mux_lba[1] = core_sd_lba[1];
assign mux_lba[2] = core_sd_lba[2];
assign mux_lba[3] = core_sd_lba[3];
assign mux_din[0] = core_sd_buff_din[0];
assign mux_din[1] = core_sd_buff_din[1];
assign mux_din[2] = core_sd_buff_din[2];
assign mux_din[3] = core_sd_buff_din[3];
assign core_sd_ack = {3'b000, mux_ack};

sd_mux #(.N(SD_IMAGES)) sd_mux(
    .clk(clk_sys),
    .reset(~pll_locked),
    .lba(mux_lba),
    .rd(core_sd_rd[3:0]),
    .wr(core_sd_wr[3:0]),
    .din(mux_din),
    .ack(mux_ack),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_din(sd_buff_din),
    .sd_ack(sd_ack)
);

/////////////////  SDRAM  /////////////////////////

wire [24:0] sdram_cpu_addr;
wire [15:0] sdram_dout;
wire [7:0] sdram_cpu_din;
wire sdram_cpu_req, sdram_cpu_rnw;
wire sdram_cpu_ack, sdram_cpu_ready;
wire [24:0] sdram_vid_addr;
wire sdram_vid_req, sdram_vid_ack, sdram_vid_ready;
wire sdram_busy;

wire [24:0] sdram_aux_addr;
wire [7:0] sdram_aux_din;
wire sdram_aux_req, sdram_aux_rnw;
wire sdram_aux_ack, sdram_aux_ready;

sdram_32r8w sdram(
    .init(~pll_locked),
    .clk(CLK_114),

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

    .sdram_cpu_addr(sdram_cpu_addr),
    .sdram_dout(sdram_dout),
    .sdram_cpu_din(sdram_cpu_din),
    .sdram_cpu_req(sdram_cpu_req),
    .sdram_cpu_rnw(sdram_cpu_rnw),
    .sdram_cpu_ack(sdram_cpu_ack),
    .sdram_cpu_ready(sdram_cpu_ready),

    .sdram_vid_addr(sdram_vid_addr),
    .sdram_vid_req(sdram_vid_req),
    .sdram_vid_ack(sdram_vid_ack),
    .sdram_vid_ready(sdram_vid_ready),

    .sdram_aux_addr(sdram_aux_addr),
    .sdram_aux_din(sdram_aux_din),
    .sdram_aux_req(sdram_aux_req),
    .sdram_aux_rnw(sdram_aux_rnw),
    .sdram_aux_ack(sdram_aux_ack),
    .sdram_aux_ready(sdram_aux_ready),

    .sdram_busy(sdram_busy)
);

wire [15:0] tape_addr;
wire [7:0] tape_data;

sdram_aux sdram_aux(
    .clk(CLK_114),
    .ioctl_download(ioctl_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_index(ioctl_index),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),
    .tape_addr(tape_addr),
    .tape_data(tape_data),
    .aux_addr(sdram_aux_addr),
    .aux_din(sdram_aux_din),
    .aux_req(sdram_aux_req),
    .aux_rnw(sdram_aux_rnw),
    .aux_ack(sdram_aux_ack),
    .aux_ready(sdram_aux_ready),
    .sdram_dout(sdram_dout)
);

/////////////////  CORE  //////////////////////////

wire [7:0] r, g, b;
wire hs, vs, hblank, vblank;
wire pix_clk;
wire [15:0] audio_left, audio_right;
wire clk_q;
wire cas_relay;
wire casdout;

coco3fpga coco3(
    .CLK_50M(1'b0),
    .CLK_114(CLK_114),
    .CLK_57(CLK_57),
    .CLK_28(CLK_28),
    .CLK_14(CLK_14),

    .COCO_RESET_N(~reset & programmed_reset_n),

    .RED_O(r),
    .GREEN_O(g),
    .BLUE_O(b),
    .H_SYNC(hs),
    .V_SYNC(vs),
    .HBLANK(hblank),
    .VBLANK(vblank),
    .PIX_CLK(pix_clk),

    .EE_N(programmed_ee),
    .PHASE(phase),

    .ps2_clk(ps2_kbd_clk),
    .ps2_data(ps2_kbd_data),
    .ps2_mouse({mouse_toggle, mouse_data}),

    .joy_use_dpad(digital_joy),
    .joy1(coco_joy1[15:0]),
    .joy2(coco_joy2[15:0]),
    .joya1(coco_ajoy1),
    .joya2(coco_ajoy2),
    .SWAP_M_J(swap_m_j),
    .P_SWITCH(~{coco_joy2[4], coco_joy1[5], coco_joy2[5], coco_joy1[4]}),
    .SWITCH(switch),

    .SOUND_LEFT(audio_left),
    .SOUND_RIGHT(audio_right),

    .ioctl_addr(ioctl_addr),
    .ioctl_data(ioctl_dout),
    .ioctl_download(ioctl_download),
    .ioctl_index({8'd0, ioctl_index}),
    .ioctl_wr(ioctl_wr),

    .sdram_sz(16'h8000),

    .img_mounted({3'b000, img_mounted}),
    .img_readonly(1'b0),
    .img_size(img_size),
    .sd_lba(core_sd_lba),
    .sd_blk_cnt(core_sd_blk_cnt),
    .sd_rd(core_sd_rd),
    .sd_wr(core_sd_wr),
    .sd_ack(core_sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(core_sd_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .GPIO(),
    .PROBE_O(),
    .PROBE_I(7'd0),
    .clk_Q_out(clk_q),
    .cas_relay(cas_relay),
    .casdout(casdout),

    .sdram_cpu_addr(sdram_cpu_addr),
    .sdram_dout(sdram_dout),
    .sdram_cpu_din(sdram_cpu_din),
    .sdram_cpu_req(sdram_cpu_req),
    .sdram_cpu_rnw(sdram_cpu_rnw),
    .sdram_cpu_ack(sdram_cpu_ack),
    .sdram_cpu_ready(sdram_cpu_ready),
    .sdram_vid_addr(sdram_vid_addr),
    .sdram_vid_req(sdram_vid_req),
    .sdram_vid_ack(sdram_vid_ack),
    .sdram_vid_ready(sdram_vid_ready),
    .sdram_busy(sdram_busy),

    .AMW_Trigger(coldboot | cfg_reset | dl_cold),
    .AMW_ACK(amw_ack),
    .RTC({rtc_toggle, rtc}),
    .F_Turbo(f_turbo),
    .turbo_speed(turbo_speed),
    .assigned_turbo_speed(),
    .Mem_Size(mem_size),
    .AUTO_MODE(auto_mode),
    .Config_Data({`BUILD_DATE, 24'd0}),
    .Display_Debug(display_debug),

    .UART_TXD(),
    .UART_RXD(1'b1),
    .UART_RTS(),
    .UART_CTS(1'b0),
    .UART_DTR(),
    .UART_DSR(1'b0)
);

/////////////////  CASSETTE  //////////////////////

cassette cassette(
    .clk(clk_sys),
    .Q(clk_q),
    .rewind(tape_rewind | (ioctl_download && ioctl_index[5:0] == 6'd2)),
    .en(cas_relay),
    .sdram_addr(tape_addr),
    .sdram_data(tape_data),
    .data(casdout)
);

/////////////////  AUDIO  /////////////////////////

wire [15:0] audio_l = {audio_left[15:14], audio_left[13] ^ (tape_sound & casdout), audio_left[12:0]};

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd57_272_727),
    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),
    .left_chan({~audio_l[15], audio_l[14:0]}),
    .right_chan({~audio_right[15], audio_right[14:0]})
);
`endif

/////////////////  VIDEO  /////////////////////////

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(r[7:4]),
    .G(g[7:4]),
    .B(b[7:4]),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hs),
    .VSync(vs),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd0),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(scanlines),
    .ypbpr(ypbpr)
);

/////////////////  LEDS  //////////////////////////

reg [SD_IMAGES-1:0] img_mounted_r = 0;

assign LED[0] = ~ioctl_download;
assign LED[1] = |img_mounted_r;
assign LED[2] = |(sd_rd | sd_wr);
assign LED[7:3] = 5'd0;

always @(posedge clk_sys)
    for (int i = 0; i < SD_IMAGES; i = i + 1)
        if (img_mounted[i] && img_size != 0)
            img_mounted_r[i] <= 1'b1;

endmodule
