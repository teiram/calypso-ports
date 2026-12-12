//============================================================================
//  Apple IIgs for the Calypso board, from Apple-IIgs_MiSTer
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

module apple2gs_calypso(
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
    output SDRAM_CKE,

    output PSRAM_CLK,
    inout [3:0] PSRAM_SIO,
    output PSRAM_CE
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
assign LED[1] = |sd_ack;
assign LED[2] = slowram_stall;
assign LED[3] = chk_done & ~chk_ok;
assign LED[7:4] = 4'd0;

`include "build_id.v"
parameter CONF_STR = {
    "APPLE2GS;;",
    "F1,ROM,Load ROM1;",
    "S0U,HDVPO ,Mount HDD 1;",
    "S1U,HDVPO ,Mount HDD 2;",
    "S2U,WOZ,Mount 3.5 Floppy;",
    "S3U,WOZ,Mount 5.25 Floppy;",
    `SEP
    "OB,ROM Version,ROM3,ROM1;",
    "OA,Force Self Test,Off,On;",
    "O23,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T1,Warm Reset;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_mem;
wire clk_vid;
wire clk_sys;
wire pll_locked;

// 114.55 MHz memories, 28.64 MHz video (pixel 14.32 MHz), 14.32 MHz core
pll pll(
    .inclk0(CLK12M),
    .c0(clk_mem),
    .c1(clk_vid),
    .c2(clk_sys),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire [31:0] joy0;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;
wire mouse_strobe;

wire [31:0] sd_lba;
wire [3:0] sd_rd;
wire [3:0] sd_wr;
wire [3:0] sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [3:0] img_mounted;
wire [63:0] img_size;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(4),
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
    .joystick_0(joy0),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),
    .mouse_strobe(mouse_strobe),

    .sd_sdhc(1'b1),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack_x(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_dout_strobe(sd_buff_wr),
    .sd_din(sd_buff_din),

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
    .clkref_n(1'b0),
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

// the core detects toggles, user_io gives one clock strobes
reg key_toggle = 1'b0;
reg mouse_toggle = 1'b0;
always @(posedge clk_sys) begin
    if (key_strobe)
        key_toggle <= ~key_toggle;
    if (mouse_strobe)
        mouse_toggle <= ~mouse_toggle;
end
wire [10:0] ps2_key = {key_toggle, key_pressed, key_extended, key_code};
wire [24:0] ps2_mouse = {mouse_toggle, mouse_y[7:0], mouse_x[7:0], mouse_flags};

/////////////////  RESET  /////////////////////////

// ROM3 (APPLE2GS.ROM, 256 KB) arrives as index 0, ROM1 (128 KB) from the OSD as index 1
wire rom1_download = ioctl_download && ioctl_index[5:0] == 6'd1;
wire rom_select = status[11];

reg rom_loaded = 1'b0;
reg rom_select_d = 1'b0;
always @(posedge clk_sys) begin
    if (ioctl_download && !rom1_download)
        rom_loaded <= 1'b1;
    rom_select_d <= rom_select;
end

wire keyboard_reset;
wire keyboard_cold_reset;
wire cold_reset = ~pll_locked | status[0] | buttons[1] | keyboard_cold_reset | ioctl_download |
    ~rom_loaded | rom_select != rom_select_d | chk_run;
wire reset = cold_reset | status[1] | keyboard_reset;

///////////////////   CORE   ///////////////////

reg ce_pix = 1'b0;
always @(posedge clk_vid)
    ce_pix <= ~ce_pix;

wire phi2;
wire phi0;
wire clk_7M;
wire [7:0] R;
wire [7:0] G;
wire [7:0] B;
wire hblank;
wire vblank;
wire hsync;
wire vsync;
wire shrg;
wire [15:0] audio_l;
wire [15:0] audio_r;

wire [23:0] addr_bus;
wire [1:0] rom_bankaddr;
wire [7:0] iigs_dout;
wire [7:0] sdram_dout;
wire we;
wire fastram_ce;
wire rom_ce;

wire [16:0] slowram_addr;
wire [7:0] slowram_din;
wire [7:0] slowram_q;
wire slowram_cs;
wire slowram_wr;
wire slowram_stall;
wire [16:0] vram_addr;
wire [7:0] vram_data;
wire [9:0] vid_h;
wire [8:0] vid_v;
wire [15:0] snd_doc_addr;
wire snd_doc_rd;
wire [7:0] snd_doc_q;
wire [15:0] snd_glu_addr;
wire snd_glu_wr;
wire [7:0] snd_glu_din;
wire [7:0] snd_glu_q;
wire snd_glu_ready;

wire [15:0] hdd_sector;
wire [7:0] hdd_ram_do;
wire [1:0] hdd_rd;
wire [1:0] hdd_wr;

wire [7:0] woz_track;
wire [15:0] woz_bit_addr;
wire woz_stable_side;
wire [7:0] woz_bit_data;
wire [31:0] woz_bit_count;
wire woz_ready;
wire woz_data_valid;
wire woz_load_complete;
wire woz_is_flux;
wire [31:0] woz_flux_size;
wire [31:0] woz_flux_total_ticks;
wire woz_wp;
wire [7:0] woz_bit_data_in;
wire woz_bit_we;
wire [15:0] woz_bit_wr_addr;
wire woz_disk_mounted;
wire floppy35_motor_on;
wire floppy_motor_on;

wire [8:0] woz5_qtrack;
wire woz5_data_valid;
wire [15:0] woz5_bit_addr;
wire [7:0] woz5_bit_data;
wire [31:0] woz5_bit_count;
wire woz5_load_complete;
wire woz5_is_flux;
wire [7:0] woz5_bit_timing;
wire [31:0] woz5_flux_size;
wire [31:0] woz5_flux_total_ticks;
wire woz5_wp;
wire [7:0] woz5_bit_data_in;
wire woz5_bit_we;
wire [15:0] woz5_bit_wr_addr;
wire woz5_disk_mounted;
wire drive35_eject_req;

// digital joystick to the ends of the paddle range (signed, centre 0)
wire [7:0] joy_x = joy0[0] ? 8'h7f : joy0[1] ? 8'h80 : 8'h00;
wire [7:0] joy_y = joy0[2] ? 8'h7f : joy0[3] ? 8'h80 : 8'h00;

iigs #(
    .RAMSIZE(64))
iigs(
    .reset(reset),
    .cold_reset(cold_reset),
    .CLK_28M(clk_vid),
    .CLK_14M(clk_sys),
    .clk_vid(clk_vid),
    .ce_pix(ce_pix),
    .timestamp(33'd0),

    .R(R),
    .G(G),
    .B(B),
    .HBlank(hblank),
    .VBlank(vblank),
    .HS(hsync),
    .VS(vsync),
    .SHRG(shrg),

    .AUDIO_L(audio_l),
    .AUDIO_R(audio_r),

    .phi2(phi2),
    .phi0(phi0),
    .clk_7M(clk_7M),

    .top_addr(addr_bus),
    .rom_bankaddr(rom_bankaddr),
    .top_dout(iigs_dout),
    .top_din(sdram_dout),
    .we(we),
    .fastram_ce(fastram_ce),
    .rom_ce(rom_ce),
    .rom_select(rom_select),

    .slowram_addr(slowram_addr),
    .slowram_din(slowram_din),
    .slowram_q(slowram_q),
    .slowram_cs(slowram_cs),
    .slowram_wr(slowram_wr),
    .vram_addr(vram_addr),
    .vram_data(vram_data),
    .vid_h(vid_h),
    .vid_v(vid_v),
    .snd_doc_addr(snd_doc_addr),
    .snd_doc_rd(snd_doc_rd),
    .snd_doc_q(snd_doc_q),
    .snd_glu_addr(snd_glu_addr),
    .snd_glu_wr(snd_glu_wr),
    .snd_glu_din(snd_glu_din),
    .snd_glu_q(snd_glu_q),
    .snd_glu_ready(snd_glu_ready),

    .ps2_key(ps2_key),
    .ps2_mouse(ps2_mouse),
    .selftest_override(status[10]),

    // native speed only, no accelerator cards
    .host_speed(3'd0),
    .accel_capable(1'b0),
    .zip_regs_en(1'b0),
    .osd_spkr_delay(1'b1),
    .osd_pdl_delay(1'b1),
    .osd_ctr_delay(1'b1),
    .osd_cps_follow(1'b0),
    .osd_irq_delay(1'b1),
    .osd_twgs_gfx(1'b1),
    .osd_twgs_snd(1'b1),
    .twgs_present(1'b0),
    .accel_cfg_speed(),
    .accel_spkr_delay(),
    .accel_pdl_delay(),
    .accel_ctr_delay(),
    .accel_cps_follow(),
    .accel_irq_delay(),
    .accel_twgs_gfx(),
    .accel_twgs_snd(),
    .nv_addr(9'd0),
    .nv_wr(1'b0),
    .nv_din(8'd0),
    .nv_dout(),
    .accel_active(),
    .mem_stall(slowram_stall),
    .dbg_hdd_dma(),

    .floppy_wp(1'b1),
    .joystick_0(joy0),
    .joystick_1(32'd0),
    .joystick_l_analog_0({joy_y, joy_x}),
    .joystick_l_analog_1(16'd0),
    .paddle_0(8'd0),
    .paddle_1(8'd0),
    .paddle_2(8'd0),
    .paddle_3(8'd0),

    .HDD_SECTOR(hdd_sector),
    .HDD_READ(hdd_rd),
    .HDD_WRITE(hdd_wr),
    .HDD_MOUNTED(img_mounted[1:0]),
    .img_readonly(1'b0),
    .img_size(img_size),
    .HDD_RAM_ADDR(sd_buff_addr),
    .HDD_RAM_DI(sd_buff_dout),
    .HDD_RAM_DO(hdd_ram_do),
    .HDD_RAM_WE(sd_buff_wr & |sd_ack[1:0]),
    .HDD_ACK(sd_ack[1:0]),

    .WOZ_TRACK3(woz_track),
    .WOZ_TRACK3_BIT_ADDR(woz_bit_addr),
    .WOZ_TRACK3_STABLE_SIDE(woz_stable_side),
    .WOZ_TRACK3_BIT_DATA(woz_bit_data),
    .WOZ_TRACK3_BIT_COUNT(woz_bit_count),
    .WOZ_TRACK3_READY(woz_ready),
    .WOZ_TRACK3_DATA_VALID(woz_data_valid),
    .WOZ_TRACK3_LOAD_COMPLETE(woz_load_complete),
    .WOZ_TRACK3_IS_FLUX(woz_is_flux),
    .WOZ_TRACK3_FLUX_SIZE(woz_flux_size),
    .WOZ_TRACK3_FLUX_TOTAL_TICKS(woz_flux_total_ticks),
    .WOZ_TRACK3_WP(woz_wp),
    .WOZ_TRACK3_BIT_DATA_IN(woz_bit_data_in),
    .WOZ_TRACK3_BIT_WE(woz_bit_we),
    .WOZ_TRACK3_BIT_WR_ADDR(woz_bit_wr_addr),

    .WOZ_TRACK1(),
    .WOZ_TRACK1_QTRACK(woz5_qtrack),
    .WOZ_TRACK1_DATA_VALID(woz5_data_valid),
    .WOZ_TRACK1_BIT_ADDR(woz5_bit_addr),
    .WOZ_TRACK1_BIT_DATA(woz5_bit_data),
    // the drive plays its track RAM whatever it holds (iwm_woz.v, the playback gate is off):
    // until the head's track is loaded it gets an empty track, which it fills with noise
    .WOZ_TRACK1_BIT_COUNT(woz5_data_valid ? woz5_bit_count : 32'd0),
    .WOZ_TRACK1_LOAD_COMPLETE(woz5_load_complete),
    .WOZ_TRACK1_IS_FLUX(woz5_is_flux),
    .WOZ_525_BIT_TIMING(woz5_bit_timing),
    .WOZ_TRACK1_FLUX_SIZE(woz5_flux_size),
    .WOZ_TRACK1_FLUX_TOTAL_TICKS(woz5_flux_total_ticks),
    .WOZ_TRACK1_WP(woz5_wp),
    .WOZ_TRACK1_BIT_DATA_IN(woz5_bit_data_in),
    .WOZ_TRACK1_BIT_WE(woz5_bit_we),
    .WOZ_TRACK1_BIT_WR_ADDR(woz5_bit_wr_addr),

    .DISK_READY({1'b0, woz_disk_mounted, 1'b0, woz5_disk_mounted}),
    .FLOPPY_WP(1'b1),

    .UART_TXD(),
    .UART_RXD(1'b1),
    .UART_RTS(),
    .UART_CTS(1'b0),
    .serial_port_printer(1'b0),
    .serial_loopback(1'b0),

    .floppy_motor_on(floppy_motor_on),
    .floppy35_motor_on(floppy35_motor_on),
    .drive35_eject_req(drive35_eject_req),

    .keyboard_reset(keyboard_reset),
    .keyboard_cold_reset(keyboard_cold_reset),
    .capslock(),
    .cache_disable(),

    .uth_slot(3'd0),
    .uth_ddr_busy(1'b1),
    .uth_ddr_burstcnt(),
    .uth_ddr_addr(),
    .uth_ddr_dout(64'd0),
    .uth_ddr_dout_ready(1'b0),
    .uth_ddr_rd(),
    .uth_ddr_din(),
    .uth_ddr_be(),
    .uth_ddr_we()
);

/////////////////  3.5" FLOPPY  ////////////////////

// mount level for the controller: a new image while one is mounted unmounts it for a
// clock first
reg woz_mount = 1'b0;
reg woz_remount = 1'b0;
reg woz_mount_d = 1'b0;
reg woz_stable_side_r;
always @(posedge clk_sys) begin
    if (drive35_eject_req) begin
        woz_mount <= 1'b0;
        woz_remount <= 1'b0;
    end else if (img_mounted[2]) begin
        if (woz_mount) begin
            woz_mount <= 1'b0;
            woz_remount <= img_size != 64'd0;
        end else
            woz_mount <= img_size != 64'd0;
    end else if (woz_remount) begin
        woz_mount <= 1'b1;
        woz_remount <= 1'b0;
    end
    woz_mount_d <= woz_mount;
    woz_stable_side_r <= woz_stable_side;
end

wire [31:0] woz_sd_lba;
wire woz_sd_rd;
wire woz_sd_wr;
wire [7:0] woz_sd_din;
wire woz_bit_we_mapped;
wire [15:0] woz_load_addr;
wire woz_load_side;
wire [7:0] woz_load_data;
wire woz_load_we;
wire woz_save;
wire woz_save_side;
wire [6:0] woz_save_blk;
wire [7:0] woz_save_q;
wire woz_save_ready;

woz_floppy_controller #(
    .IS_35_INCH(1))
woz_ctrl(
    .clk(clk_sys),
    .reset(reset),

    .sd_lba(woz_sd_lba),
    .sd_rd(woz_sd_rd),
    .sd_wr(woz_sd_wr),
    .sd_ack(sd_ack[2]),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_blk(5'd0),
    .sd_blk_cnt(),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(woz_sd_din),
    .sd_buff_wr(sd_buff_wr),

    .img_mounted(woz_mount),
    .img_readonly(1'b0),
    .img_size(img_size),

    .track_id(woz_track),
    .ready(woz_ready),
    .disk_mounted(woz_disk_mounted),
    .busy(),
    .active(floppy35_motor_on),

    .bit_count(woz_bit_count),
    .bit_addr(woz_bit_addr),
    .stable_side(woz_stable_side_r),
    .bit_data_in(woz_bit_data_in),
    .bit_we(woz_bit_we),
    .bit_wr_addr(woz_bit_wr_addr),
    .bit_we_mapped(woz_bit_we_mapped),

    .ram_load_addr(woz_load_addr),
    .ram_load_side(woz_load_side),
    .ram_load_data(woz_load_data),
    .ram_load_we(woz_load_we),
    .ram_save(woz_save),
    .ram_save_side(woz_save_side),
    .ram_save_blk(woz_save_blk),
    .ram_save_q(woz_save_q),

    .track_load_complete(woz_load_complete),
    .is_flux_track(woz_is_flux),
    .flux_data_size(woz_flux_size),
    .flux_total_ticks(woz_flux_total_ticks),
    .track_data_valid(woz_data_valid),
    .disk_type_mismatch(),
    .disk_write_protected(woz_wp),
    .optimal_bit_timing(),
    .dbg_load_sum(),
    .dbg_load_bytes(),
    .dbg_load_blocks()
);

// last byte of the track, where the drive wraps to 0
wire [31:0] woz_bit_bytes = (woz_bit_count + 32'd7) >> 3;
wire [15:0] woz_last_byte = woz_is_flux ? woz_flux_size[15:0] - 16'd1 : woz_bit_bytes[15:0] - 16'd1;

// two clk_sys after phi2: the CPU read of the cycle has started (see MEMORY)
reg phi2_dd = 1'b0;

wire trk_wr_req;
wire trk_wr_busy;
wire [24:1] trk_wr_addr;
wire trk_wr_l;
wire trk_wr_h;
wire [15:0] trk_wr_din;
wire trk_rd_req;
wire trk_rd_ack;
wire [24:1] trk_rd_addr;
wire [127:0] trk_rd_line;

woz_track_sdram woz_track_ram(
    .clk(clk_sys),
    .flush(reset | (woz_mount != woz_mount_d)),

    .rd_addr(woz_bit_addr),
    .rd_side(woz_stable_side_r),
    .rd_q(woz_bit_data),
    .wr_we(woz_bit_we_mapped),
    .wr_addr(woz_bit_wr_addr),
    .wr_side(woz_track[0]),
    .wr_data(woz_bit_data_in),
    .last_byte(woz_last_byte),
    .rd_slot(phi2_dd),

    .ld_we(woz_load_we),
    .ld_addr(woz_load_addr),
    .ld_side(woz_load_side),
    .ld_data(woz_load_data),

    .sv_active(woz_save),
    .sv_side(woz_save_side),
    .sv_blk(woz_save_blk),
    .sv_addr(sd_buff_addr),
    .sv_q(woz_save_q),
    .sv_ready(woz_save_ready),

    .mem_wr_req(trk_wr_req),
    .mem_wr_busy(trk_wr_busy),
    .mem_wr_addr(trk_wr_addr),
    .mem_wr_l(trk_wr_l),
    .mem_wr_h(trk_wr_h),
    .mem_wr_din(trk_wr_din),
    .mem_rd_req(trk_rd_req),
    .mem_rd_ack(trk_rd_ack),
    .mem_rd_addr(trk_rd_addr),
    .mem_rd_line(trk_rd_line)
);

/////////////////  5.25" FLOPPY  ////////////////////

reg woz5_mount = 1'b0;
reg woz5_remount = 1'b0;
always @(posedge clk_sys) begin
    if (img_mounted[3]) begin
        if (woz5_mount) begin
            woz5_mount <= 1'b0;
            woz5_remount <= img_size != 64'd0;
        end else
            woz5_mount <= img_size != 64'd0;
    end else if (woz5_remount) begin
        woz5_mount <= 1'b1;
        woz5_remount <= 1'b0;
    end
end

// TMAP index (quarter tracks): the drive model's head sits 2 quarter tracks above the
// WOZ convention (see Apple-IIgs.sv)
wire [7:0] woz5_track = woz5_qtrack >= 9'd2 ? woz5_qtrack[7:0] - 8'd2 : 8'd0;

wire [31:0] woz5_sd_lba;
wire woz5_sd_rd;
wire woz5_sd_wr;
wire [7:0] woz5_sd_din;
wire woz5_bit_we_mapped;
wire [15:0] woz5_load_addr;
wire [7:0] woz5_load_data;
wire woz5_load_we;
wire woz5_save;
wire [6:0] woz5_save_blk;
wire [7:0] woz5_save_q;

woz_floppy_controller #(
    .IS_35_INCH(0))
woz5_ctrl(
    .clk(clk_sys),
    .reset(reset),

    .sd_lba(woz5_sd_lba),
    .sd_rd(woz5_sd_rd),
    .sd_wr(woz5_sd_wr),
    .sd_ack(sd_ack[3]),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_blk(5'd0),
    .sd_blk_cnt(),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(woz5_sd_din),
    .sd_buff_wr(sd_buff_wr),

    .img_mounted(woz5_mount),
    .img_readonly(1'b0),
    .img_size(img_size),

    .track_id(woz5_track),
    .ready(),
    .disk_mounted(woz5_disk_mounted),
    .busy(),
    .active(floppy_motor_on),

    .bit_count(woz5_bit_count),
    .bit_addr(woz5_bit_addr),
    .stable_side(1'b0),
    .bit_data_in(woz5_bit_data_in),
    .bit_we(woz5_bit_we),
    .bit_wr_addr(woz5_bit_wr_addr),
    .bit_we_mapped(woz5_bit_we_mapped),

    .ram_load_addr(woz5_load_addr),
    .ram_load_side(),
    .ram_load_data(woz5_load_data),
    .ram_load_we(woz5_load_we),
    .ram_save(woz5_save),
    .ram_save_side(),
    .ram_save_blk(woz5_save_blk),
    .ram_save_q(woz5_save_q),

    .track_load_complete(woz5_load_complete),
    .is_flux_track(woz5_is_flux),
    .flux_data_size(woz5_flux_size),
    .flux_total_ticks(woz5_flux_total_ticks),
    .track_data_valid(woz5_data_valid),
    .disk_type_mismatch(),
    .disk_write_protected(woz5_wp),
    .optimal_bit_timing(woz5_bit_timing),
    .dbg_load_sum(),
    .dbg_load_bytes(),
    .dbg_load_blocks()
);

woz_track_bram woz5_track_ram(
    .clk(clk_sys),

    .rd_addr(woz5_bit_addr),
    .rd_q(woz5_bit_data),
    .wr_we(woz5_bit_we_mapped),
    .wr_addr(woz5_bit_wr_addr),
    .wr_data(woz5_bit_data_in),

    .ld_we(woz5_load_we),
    .ld_addr(woz5_load_addr),
    .ld_data(woz5_load_data),

    .sv_active(woz5_save),
    .sv_blk(woz5_save_blk),
    .sv_addr(sd_buff_addr),
    .sv_q(woz5_save_q)
);

/////////////////  SD SLOTS  ////////////////////

// The io controller serves the highest requesting slot (user_io drive_sel). A rising
// sd_wr resets sd_buff_addr in user_io, so it only rises with no transfer going on.
wire [3:0] sd_wr_want = {woz5_sd_wr, woz_sd_wr & woz_save_ready, hdd_wr};
reg [3:0] sd_wr_en = 4'd0;
always @(posedge clk_sys)
    sd_wr_en <= sd_wr_want & (sd_wr_en | {4{~|sd_ack}});

assign sd_rd = {woz5_sd_rd, woz_sd_rd, hdd_rd};
assign sd_wr = sd_wr_want & sd_wr_en;
assign sd_lba = sd_rd[3] | sd_wr[3] ? woz5_sd_lba :
                sd_rd[2] | sd_wr[2] ? woz_sd_lba :
                {16'd0, hdd_sector};
assign sd_buff_din = sd_ack[3] ? woz5_sd_din :
                     sd_ack[2] ? woz_sd_din :
                     hdd_ram_do;

/////////////////  MEMORY  ////////////////////////

// SDRAM: fast RAM from 0, ROM1 at $780000 and ROM3 at $7C0000 (byte addresses)
wire [22:0] cpu_sdram_addr =
    (rom_ce & ~we & ~rom_select) ? {5'b11111, rom_bankaddr, addr_bus[15:0]} :
    (rom_ce & ~we & rom_select) ? {6'b111100, rom_bankaddr[0], addr_bus[15:0]} :
    addr_bus[22:0];

// writes commit at phi2 (end of the cycle), reads start one clock later (native speed
// timing of the MiSTer core)
reg phi2_d = 1'b0;
reg wr_req = 1'b0;
wire wr_ack;
reg [24:1] wr_addr;
reg wr_wrl;
reg wr_wrh;
reg [15:0] wr_din;
reg nat_req = 1'b0;
wire nat_ack;
reg [24:1] nat_addr;
reg nat_bsel;
wire [15:0] nat_dout;
reg [7:0] nat_data;

// ROM3 is read back from the SDRAM after the download and on each Reset, and its byte
// sum checked against the downloaded one (CPU held in reset meanwhile, LED3 if wrong)
reg [15:0] dl_sum = 16'd0;
reg [17:0] dl_last = 18'd0;
reg chk_run = 1'b0;
reg chk_done = 1'b0;
reg chk_ok = 1'b0;
reg [17:0] chk_addr;
reg [15:0] chk_sum;
reg [1:0] chk_step;
reg chk_dl_d = 1'b0;
reg chk_rst_d = 1'b0;
wire rom3_download = ioctl_download & ~rom1_download;

always @(posedge clk_sys) begin
    phi2_d <= phi2;
    phi2_dd <= phi2_d;
    chk_dl_d <= rom3_download;
    chk_rst_d <= status[0];

    if (rom3_download & ~chk_dl_d)
        dl_sum <= 16'd0;
    else if (rom3_download & ioctl_wr) begin
        dl_sum <= dl_sum + {8'd0, ioctl_dout};
        dl_last <= ioctl_addr[17:0];
    end

    if ((chk_dl_d & ~rom3_download) | (chk_rst_d & ~status[0] & rom_loaded)) begin
        chk_run <= 1'b1;
        chk_done <= 1'b0;
        chk_addr <= 18'd0;
        chk_sum <= 16'd0;
        chk_step <= 2'd0;
    end else if (chk_run) begin
        case (chk_step)
            2'd0: begin
                nat_addr <= {2'b00, 5'b11111, chk_addr[17:1]};
                nat_bsel <= chk_addr[0];
                nat_req <= ~nat_req;
                chk_step <= 2'd1;
            end
            2'd1: begin
                if (nat_ack == nat_req)
                    chk_step <= 2'd2;
            end
            2'd2: begin
                // nat_data took the word on the clock the ack was seen
                chk_step <= 2'd3;
            end
            default: begin
                chk_sum <= chk_sum + {8'd0, nat_data};
                chk_addr <= chk_addr + 18'd1;
                chk_step <= 2'd0;
                if (chk_addr == dl_last) begin
                    chk_run <= 1'b0;
                    chk_done <= 1'b1;
                    chk_ok <= chk_sum + {8'd0, nat_data} == dl_sum;
                end
            end
        endcase
    end else if (phi2_d & ~we & (fastram_ce | rom_ce)) begin
        nat_addr <= {2'b00, cpu_sdram_addr[22:1]};
        nat_bsel <= cpu_sdram_addr[0];
        nat_req <= ~nat_req;
    end
    nat_data <= nat_bsel ? nat_dout[15:8] : nat_dout[7:0];

    if (phi2 & we & fastram_ce & ~slowram_stall) begin
        wr_addr <= {3'b000, addr_bus[21:1]};
        wr_din <= {iigs_dout, iigs_dout};
        wr_wrl <= ~addr_bus[0];
        wr_wrh <= addr_bus[0];
        wr_req <= ~wr_req;
    end
end
assign sdram_dout = nat_data;

// ROM download; the track RAM writes share the channel (never both: the machine is
// in reset while downloading)
reg up_req = 1'b0;
wire up_ack;
reg [24:1] up_addr;
reg up_wrl;
reg up_wrh;
reg [15:0] up_din;

wire [22:0] ioctl_sdram_addr = rom1_download ?
    {6'b111100, ioctl_addr[16:0]} :
    {5'b11111, ioctl_addr[17:0]};

// ch2 changes hands with no write pending
wire ch2_idle = up_ack == (up_req ^ trk_wr_req);
reg ch2_up = 1'b0;
assign trk_wr_busy = ioctl_download | ch2_up | ~ch2_idle;

always @(posedge clk_sys) begin
    if (ch2_idle)
        ch2_up <= ioctl_download;
    if (ioctl_wr & ioctl_download) begin
        up_addr <= {2'b00, ioctl_sdram_addr[22:1]};
        up_din <= {ioctl_dout, ioctl_dout};
        up_wrl <= ~ioctl_sdram_addr[0];
        up_wrh <= ioctl_sdram_addr[0];
        up_req <= ~up_req;
    end
end

sdram_burst sdram(
    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_CLK(SDRAM_CLK),
    .SDRAM_CKE(SDRAM_CKE),

    .init(~pll_locked),
    .clk(clk_mem),

    .addr0(wr_addr),
    .wrl0(wr_wrl),
    .wrh0(wr_wrh),
    .din0(wr_din),
    .dout0(),
    .req0(wr_req),
    .ack0(wr_ack),

    .addr1(trk_rd_addr),
    .wrl1(1'b0),
    .wrh1(1'b0),
    .din1(16'd0),
    .dout1(trk_rd_line),
    .req1(trk_rd_req),
    .ack1(trk_rd_ack),

    .addr2(ch2_up ? up_addr : trk_wr_addr),
    .wrl2(ch2_up ? up_wrl : trk_wr_l),
    .wrh2(ch2_up ? up_wrh : trk_wr_h),
    .din2(ch2_up ? up_din : trk_wr_din),
    .dout2(),
    .req2(up_req ^ trk_wr_req),
    .ack2(up_ack),

    .addr3(nat_addr),
    .dout3(nat_dout),
    .req3(nat_req),
    .ack3(nat_ack)
);

slowram_psram slowram(
    .clk_mem(clk_mem),
    .clk_sys(clk_sys),
    .clk_vid(clk_vid),
    .ce_pix(ce_pix),
    .init(~pll_locked),
    .reset(reset),

    .phi2(phi2),
    .cpu_addr(slowram_addr),
    .cpu_din(slowram_din),
    .cpu_dout(slowram_q),
    .cpu_cs(slowram_cs),
    .cpu_we(slowram_wr),
    .cpu_stall(slowram_stall),

    .snd_doc_rd(snd_doc_rd),
    .snd_doc_addr(snd_doc_addr),
    .snd_doc_q(snd_doc_q),
    .snd_glu_addr(snd_glu_addr),
    .snd_glu_wr(snd_glu_wr),
    .snd_glu_din(snd_glu_din),
    .snd_glu_q(snd_glu_q),
    .snd_glu_ready(snd_glu_ready),

    .vid_addr(vram_addr),
    .vid_data(vram_data),
    .vid_h(vid_h),
    .vid_v(vid_v),
    .shrg(shrg),

    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE)
);

///////////////////   VIDEO   ///////////////////

wire [VGA_BITS-1:0] vga_r;
wire [VGA_BITS-1:0] vga_g;
wire [VGA_BITS-1:0] vga_b;
wire vga_hs;
wire vga_vs;

mist_video #(
    .COLOR_DEPTH(8),
    .SD_HCNT_WIDTH(10),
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
    .HSync(hsync),
    .VSync(vsync),
    .VGA_R(vga_r),
    .VGA_G(vga_g),
    .VGA_B(vga_b),
    .VGA_VS(vga_vs),
    .VGA_HS(vga_hs),
    .ce_divider(3'd1),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[3:2]),
    .ypbpr(ypbpr)
);

// Switching VGA pins can disturb the PSRAM reads (mac-lc): the pins change on the second
// clk_mem edge after the clk_vid edge (4/8 of clk_mem), in the I/O cells. On the board no
// read errors were seen at 0/8, 2/8, 4/8 or 6/8.
reg vid_tgl = 1'b0;
always @(posedge clk_vid)
    vid_tgl <= ~vid_tgl;

reg vid_tgl_m = 1'b0;
reg [1:0] vga_p = 2'd0;
reg [3*VGA_BITS+1:0] vga_pins;
// clk_mem edge after the clk_vid edge: 0 (2/8) to 3 (8/8)
wire [1:0] vga_p_now = vid_tgl != vid_tgl_m ? 2'd0 : vga_p;
always @(posedge clk_mem) begin
    vid_tgl_m <= vid_tgl;
    vga_p <= vga_p_now + 2'd1;
    if (vga_p_now == 2'd1)
        vga_pins <= {vga_hs, vga_vs, vga_r, vga_g, vga_b};
end
assign {VGA_HS, VGA_VS, VGA_R, VGA_G, VGA_B} = vga_pins;

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd14_318_182),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_l),
    .right_chan(audio_r)
);
`endif

endmodule
