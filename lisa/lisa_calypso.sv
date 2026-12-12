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

module lisa_calypso(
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

`include "build_id.v"
parameter CONF_STR = {
    "LISA;;",
    "S0U,IMGVHD,Mount Hard Disk;",
    "S1U,DC4DSKIMG,Mount Floppy;",
    `SEP
    "O34,RAM Size,2MB,1.5MB,1MB,512KB;",
    `SEP
    "ODE,Screen Color,Paper White,Green CRT,Amber CRT;",
    "O9A,Scanlines,Off,25%,50%,75%;",
    "-;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

// 40.75 MHz, half the MiSTer clock (1x speed only): every Lisa clock is an enable
// divided from it (clock_divider.v)
wire clk_sys;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire [31:0] sd_lba;
wire [1:0] sd_rd;
wire [1:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [1:0] img_mounted;
wire img_readonly = 1'b0;
wire [63:0] img_size;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;
wire mouse_strobe;

wire [63:0] rtc;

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
    .rtc(rtc),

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
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_din(sd_buff_din),
    .sd_dout_strobe(sd_buff_wr),

    .img_mounted(img_mounted),
    .img_size(img_size)
);

// MiSTer style ps2_key / ps2_mouse, bit 10 / 24 toggles with each event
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

// The RTC bytes arrive one at a time: take a copy (and toggle bit 64) once they stay the same
reg [63:0] rtc_last;
reg [9:0] rtc_quiet;
reg [64:0] rtc_hps = 65'd0;

always @(posedge clk_sys) begin
    rtc_last <= rtc;
    if (rtc != rtc_last) begin
        rtc_quiet <= 10'd0;
    end else if (rtc_quiet != 10'h3ff) begin
        rtc_quiet <= rtc_quiet + 10'd1;
    end else if (rtc[63:56] == 8'h40 && rtc != rtc_hps[63:0]) begin
        rtc_hps <= {~rtc_hps[64], rtc};
    end
end

/////////////////  RESET  /////////////////////////

reg n_reset = 1'b0;
reg [15:0] rst_cnt;

always @(posedge clk_sys) begin
    if (!pll_locked || status[0] || buttons[1]) begin
        rst_cnt <= 16'hffff;
        n_reset <= 1'b0;
    end else if (rst_cnt != 16'd0) begin
        rst_cnt <= rst_cnt - 16'd1;
    end else begin
        n_reset <= 1'b1;
    end
end

/////////////////  DISKS  /////////////////////////

// slot 0: ProFile hard disk, slot 1: Sony 400K floppy
wire [31:0] hd_lba;
wire hd_rd;
wire hd_wr;
wire hd_ack;
wire hd_strobe;
wire [8:0] hd_addr;
wire [7:0] hd_din;
wire [7:0] hd_buff_addr;
wire [15:0] hd_buff_dout;
wire [15:0] hd_buff_din;
wire hd_buff_wr;

wire [31:0] fd_lba;
wire fd_rd;
wire fd_wr;
wire fd_ack;
wire fd_strobe;
wire [8:0] fd_addr;
wire [7:0] fd_din;
wire [7:0] fd_buff_addr;
wire [15:0] fd_buff_dout;
wire [15:0] fd_buff_din;
wire fd_buff_wr;

sd_mux sd_mux(
    .clk(clk_sys),
    .reset(~pll_locked),

    .lba0(hd_lba),
    .rd0(hd_rd),
    .wr0(hd_wr),
    .din0(hd_din),
    .ack0(hd_ack),
    .strobe0(hd_strobe),
    .addr0(hd_addr),

    .lba1(fd_lba),
    .rd1(fd_rd),
    .wr1(fd_wr),
    .din1(fd_din),
    .ack1(fd_ack),
    .strobe1(fd_strobe),
    .addr1(fd_addr),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_din(sd_buff_din),
    .sd_ack(sd_ack),
    .sd_dout_strobe(sd_buff_wr),
    .sd_buff_addr(sd_buff_addr)
);

sd_wide hd_wide(
    .clk(clk_sys),

    .addr(hd_addr),
    .dout(sd_buff_dout),
    .dout_strobe(hd_strobe),
    .din(hd_din),

    .buff_addr(hd_buff_addr),
    .buff_dout(hd_buff_dout),
    .buff_wr(hd_buff_wr),
    .buff_din(hd_buff_din)
);

sd_wide fd_wide(
    .clk(clk_sys),

    .addr(fd_addr),
    .dout(sd_buff_dout),
    .dout_strobe(fd_strobe),
    .din(fd_din),

    .buff_addr(fd_buff_addr),
    .buff_dout(fd_buff_dout),
    .buff_wr(fd_buff_wr),
    .buff_din(fd_buff_din)
);

// ProFile on the Lisa's parallel port
wire profile_cmd_n;
wire profile_bsy_n;
wire profile_r_w;
wire profile_strb_n;
wire profile_pres_n;
wire profile_parity_n;
wire [7:0] pd_lisa_out;
wire [7:0] pd_profile_out;
wire profile_pd_oe;
wire [7:0] pd_to_lisa = profile_pd_oe ? pd_profile_out : pd_lisa_out;
wire [7:0] pd_to_profile = !profile_r_w ? pd_lisa_out : pd_to_lisa;

profile profile(
    .clk(clk_sys),
    .reset(~n_reset),

    ._PRES(profile_pres_n),
    ._CMD(profile_cmd_n),
    ._PSTRB(profile_strb_n),
    .R_W(profile_r_w),
    ._BSY(profile_bsy_n),
    ._PARITY(profile_parity_n),
    .PD_i(pd_to_profile),
    .PD_o(pd_profile_out),
    .PD_oe_o(profile_pd_oe),

    .sd_lba(hd_lba),
    .sd_rd(hd_rd),
    .sd_wr(hd_wr),
    .sd_ack(hd_ack),
    .sd_buff_addr(hd_buff_addr),
    .sd_buff_dout(hd_buff_dout),
    .sd_buff_din(hd_buff_din),
    .sd_buff_wr(hd_buff_wr),
    .img_mounted(img_mounted[0]),
    .img_size(img_size)
);

// Sony drive on the floppy controller's internal drive connector
wire [3:0] flp_ph;
wire flp_hds;
wire flp_mt0;
wire flp_mt1;
wire flp_dr0_n;
wire flp_dr1_n;
wire flp_wrd;
wire flp_wrq_n;
wire flp_rda;

sony_drive sony_drive(
    .clk_sys(clk_sys),
    .reset(~n_reset),

    .PH(flp_ph),
    .HDS(flp_hds),
    .MT0(flp_mt0),
    .MT1(flp_mt1),
    ._DR0(flp_dr0_n),
    ._DR1(flp_dr1_n),
    .WRD(flp_wrd),
    ._WRQ(flp_wrq_n),
    .rda_serial(flp_rda),

    .img_mounted(img_mounted[1]),
    .img_size(img_size),
    .img_readonly(img_readonly),
    .disk_present(),

    .sd_lba(fd_lba),
    .sd_rd(fd_rd),
    .sd_wr(fd_wr),
    .sd_ack(fd_ack),
    .sd_buff_addr(fd_buff_addr),
    .sd_buff_dout(fd_buff_dout),
    .sd_buff_din(fd_buff_din),
    .sd_buff_wr(fd_buff_wr)
);

/////////////////  KEYBOARD AND MOUSE  ////////////

wire usbclk_en;
wire [7:0] hid_key_code;
wire hid_key_press;
wire hid_report;

ps2_to_usb_hid ps2_to_usb_hid(
    .clk(clk_sys),
    .reset(~n_reset),
    .ps2_key(ps2_key),
    .key_press(hid_key_press),
    .key_code(hid_key_code),
    .report(hid_report)
);

// Keyboard line: wired-AND of the Lisa side and the keyboard
wire kbd_line_lisa;
wire kbd_line_kbd;
wire kbd_line = kbd_line_lisa & kbd_line_kbd;
wire caps_lock_led;

usb_keyboard_interface usb_keyboard_interface(
    .clk_sys(clk_sys),
    .usbclk_en(usbclk_en),
    .usbrst(n_reset),
    .key_code_in(hid_key_code),
    .key_press_in(hid_key_press),
    .report(hid_report),
    .KBD_in(kbd_line),
    .KBD_out(kbd_line_kbd),
    .caps_lock_led(caps_lock_led)
);

// One report per mouse packet, taken on a usbclk_en tick
reg mouse_report = 1'b0;
reg old_mouse_toggle = 1'b0;

always @(posedge clk_sys) begin
    old_mouse_toggle <= mouse_toggle;
    if (usbclk_en && mouse_report)
        mouse_report <= 1'b0;
    if (mouse_toggle != old_mouse_toggle)
        mouse_report <= 1'b1;
end

wire [6:0] mouse_lisa;

usb_mouse_interface usb_mouse_interface(
    .clk_sys(clk_sys),
    .usbclk_en(usbclk_en),
    .usbrst(n_reset),
    .mouse_dx_in(ps2_mouse[15:8]),
    .mouse_dy_in(-ps2_mouse[23:16]),
    .mouse_btn_in({5'b0, ps2_mouse[2:0]}),
    .report(mouse_report),
    .M(mouse_lisa)
);

// Power button: pressed once after configuration, and with F11
reg [27:0] pwron_cnt = 28'd0;
reg auto_pwr_done = 1'b0;
reg [19:0] pwr_pulse = 20'd0;
reg old_key_toggle = 1'b0;

always @(posedge clk_sys) begin
    if (!pwron_cnt[27])
        pwron_cnt <= pwron_cnt + 28'd1;
    if (pwron_cnt[25] && !auto_pwr_done) begin
        auto_pwr_done <= 1'b1;
        pwr_pulse <= 20'hfffff;
    end
    old_key_toggle <= key_toggle;
    if (key_toggle != old_key_toggle && key_pressed && !key_extended && key_code == 8'h78)
        pwr_pulse <= 20'hfffff;
    if (pwr_pulse != 20'd0)
        pwr_pulse <= pwr_pulse - 20'd1;
end

wire pwrsw_n = pwr_pulse == 20'd0;

/////////////////  RTC  ///////////////////////////

wire [63:0] rtc_nibbles;
wire rtc_valid;
wire rtc_load_req;

rtc_lisa rtc_lisa(
    .clk(clk_sys),
    .rst(~pll_locked),
    .rtc(rtc_hps),
    .nibbles(rtc_nibbles),
    .valid(rtc_valid),
    .load_req(rtc_load_req)
);

///////////////////   CORE   ///////////////////

wire _CE_SRAM;
wire _OE_SRAM;
wire _WE_SRAM;
wire _UDS_SRAM;
wire _LDS_SRAM;
wire [20:1] A_SRAM;
wire [15:0] D_SRAM;
wire _RAS_SRAM;
wire _CAS_SRAM;

wire hsync_n;
wire vid;
wire tone;
wire [2:0] vc;
wire pixel_ce;
wire va_overflow;
wire lisa_on;

top top(
    .sysclk(clk_sys),
    .clk_sys(clk_sys),

    ._VSYNC(),
    ._HSYNC(hsync_n),
    .VID(vid),
    .CONT(),
    .INVID(1'b1),
    .SCANLINES(1'b0),
    .FRAMERATE_SEL(1'b1),

    .TONE(tone),
    .VC(vc),

    .HDMI_CLK_N(),
    .HDMI_CLK_P(),
    .HDMI_D_N(),
    .HDMI_D_P(),

    ._CE_SRAM(_CE_SRAM),
    ._OE_SRAM(_OE_SRAM),
    ._WE_SRAM(_WE_SRAM),
    ._UDS_SRAM(_UDS_SRAM),
    ._LDS_SRAM(_LDS_SRAM),
    .A_SRAM(A_SRAM),
    .D_SRAM(D_SRAM),
    ._RAS_SRAM(_RAS_SRAM),
    ._CAS_SRAM(_CAS_SRAM),

    .RAM_SEL(~status[4:3]),

    .ESFLOPPY_COMM_BUS(),
    .RDA_ESFLOPPY(flp_rda),
    .WRD_ESFLOPPY(flp_wrd),
    .SNS_ESFLOPPY(1'b1),
    ._WRQ_ESFLOPPY(flp_wrq_n),
    .HDS_ESFLOPPY(flp_hds),
    .PH_ESFLOPPY(flp_ph),
    .MT1_ESFLOPPY(flp_mt1),
    .MT0_ESFLOPPY(flp_mt0),
    ._DR1_ESFLOPPY(flp_dr1_n),
    ._DR0_ESFLOPPY(flp_dr0_n),
    .PWM_ESFLOPPY(),
    .LEFT_ESFLOPPY(1'b1),
    .OK_ESFLOPPY(1'b1),
    .RIGHT_ESFLOPPY(1'b1),

    .RDA_EXTFLOPPY(1'b1),
    .WRD_EXTFLOPPY(),
    .SNS_EXTFLOPPY(1'b1),
    ._WRQ_EXTFLOPPY(),
    .HDS_EXTFLOPPY(),
    .PH_EXTFLOPPY(),
    .MT1_EXTFLOPPY(),
    .MT0_EXTFLOPPY(),
    ._DR1_EXTFLOPPY(),
    ._DR0_EXTFLOPPY(),
    .PWM_EXTFLOPPY(),
    .FLOPPY_SRC(1'b0),

    .ESPROFILE_COMM_BUS(),
    ._CMD_ESPROFILE(profile_cmd_n),
    ._BSY_ESPROFILE(profile_bsy_n),
    .R_W_ESPROFILE(profile_r_w),
    ._STRB_ESPROFILE(profile_strb_n),
    ._PRES_ESPROFILE(profile_pres_n),
    ._PARITY_ESPROFILE(profile_parity_n),
    .OCD_ESPROFILE(1'b0),
    .PD_ESPROFILE_in(pd_to_lisa),
    .PD_ESPROFILE_out(pd_lisa_out),

    ._CMD_EXTPROFILE(),
    ._BSY_EXTPROFILE(1'b1),
    .R_W_EXTPROFILE(),
    ._STRB_EXTPROFILE(),
    ._PRES_EXTPROFILE(),
    ._PARITY_EXTPROFILE(1'b0),
    .OCD_EXTPROFILE(1'b0),
    .PD_EXTPROFILE(),

    .HDD_SRC(1'b0),

    .KBD_DN(),
    .KBD_DP(),
    .KBD_line_in(kbd_line),
    .KBD_line_out(kbd_line_lisa),
    .KBD_SEL(1'b0),

    .MOUSE_DN(),
    .MOUSE_DP(),
    .M_LISA(mouse_lisa),
    .MOUSE_SEL(1'b0),

    .GPIO(6'b0),
    .SYNCA(1'b0),
    .TXDA(),
    .RTSA(),
    .DTRA(),
    .RXDA(1'b1),
    .CTSA(1'b0),
    .DCDA(1'b0),
    .TRXCA(),
    .RTXCA(1'b1),
    .TXDB(),
    .DTRB(),
    .RTSB(),
    .RXDB(1'b1),
    .CTSB_TRXCB(1'b0),
    .INTERNAL_SCC_EN(),

    ._PWRSW(pwrsw_n),
    .ON(lisa_on),
    ._RSTSW(n_reset),
    ._RESET(),
    ._NMISW(1'b1),

    .SPEED_SEL(2'b00),
    .CPU_ROM_SEL(1'b0),
    .IO_ROM_SEL(1'b0),
    .usbclk_en(usbclk_en),

    .rtc_nibbles(rtc_nibbles),
    .rtc_valid(rtc_valid),
    .rtc_load_req(rtc_load_req),
    .rtc_seed_done(),

    .pll_locked(pll_locked),
    .pixel_ce(pixel_ce),
    .dbg_va(va_overflow),
    .dbg_clr()
);

assign LED[0] = sd_ack;
assign LED[1] = lisa_on;
assign LED[7:2] = 6'd0;

/////////////////  MEMORY  ////////////////////////

// The Lisa memory cycle in the SDRAM: ACTIVATE on _RAS, READ/WRITE on _CAS
wire [15:0] sdram_dout;

assign D_SRAM = _OE_SRAM ? 16'bZ : sdram_dout;

sdram_lisa sdram_lisa(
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
    .clk(clk_sys),
    .dotck_en(pixel_ce),

    .ras_n(_RAS_SRAM),
    .cas_n(_CAS_SRAM),
    .addr(A_SRAM),
    .we(_OE_SRAM),
    .wrl(~_LDS_SRAM),
    .wrh(~_UDS_SRAM),
    .din(D_SRAM),
    .dout(sdram_dout),
    .rd_dly(2'b00),
    .refresh_cnt(),
    .access_cnt()
);

///////////////////   VIDEO   ///////////////////

wire pixel;
wire hsync;
wire vsync;
wire hblank;
wire vblank;

lisa_video lisa_video(
    .clk(clk_sys),
    .ce(pixel_ce),

    .hsync_n(hsync_n),
    .va_overflow(va_overflow),
    .vid(vid),

    .pixel(pixel),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank)
);

wire [7:0] gray = pixel ? 8'hff : 8'h00;
reg [7:0] R;
reg [7:0] G;
reg [7:0] B;

always @(*) begin
    case (status[14:13])
        2'b01: begin
            R = 8'h00;
            G = gray;
            B = 8'h00;
        end
        2'b10: begin
            R = gray;
            G = {gray[7:1], 1'b0} + {gray[7:2], 2'b00};
            B = 8'h00;
        end
        default: begin
            R = gray;
            G = gray;
            B = gray;
        end
    endcase
end

mist_video #(
    .COLOR_DEPTH(8),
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
    .scanlines(status[10:9]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

// Square wave (TONE) with a 3-bit volume (VC)
reg [15:0] audio;

always @(posedge clk_sys) begin
    reg [14:0] ampl;
    case (vc)
        3'd0: ampl = 15'd0;
        3'd1: ampl = 15'd2000;
        3'd2: ampl = 15'd4000;
        3'd3: ampl = 15'd6000;
        3'd4: ampl = 15'd8000;
        3'd5: ampl = 15'd12000;
        3'd6: ampl = 15'd18000;
        3'd7: ampl = 15'd24000;
    endcase
    audio <= tone ? {1'b0, ampl} : -{1'b0, ampl};
end

`ifdef I2S_AUDIO
i2s i2s (
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd40_750_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
