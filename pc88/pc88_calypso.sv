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

module pc88_calypso(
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
assign LED[1] = disk_led | (|sd_rd) | (|sd_wr);
assign LED[2] = cmt_play_run;
assign LED[3] = ~rom_loaded;
assign LED[7:4] = 4'd0;

`include "build_id.v"
parameter CONF_STR = {
    "PC8801;;",
    "F0,ROM,Load ROM;",
    `SEP
    "S0U,D88,Mount Disk 1;",
    "S1U,D88,Mount Disk 2;",
    "TF,Save changes to Disk 1;",
    "TG,Save changes to Disk 2;",
    "S2U,T88CMT,Mount Tape;",
    `SEP
    "O78,Mode,N88V2,N88V1H,N88V1S,N;",
    "O9,Speed,4MHz,8MHz;",
    "OA,Basic mode,Basic,Terminal;",
    "OB,Cols,80,40;",
    "OC,Lines,25,20;",
    "OD,Disk boot,Enable,Disable;",
    `SEP
    "OK,Input,Joypad,Mouse;",
    "O34,Scanlines,Off,25%,50%,75%;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_ram;
wire clk_sys;
wire clk_emu;
wire clk_sdram;
wire pll_locked;

// 75 MHz, 18.75 MHz (exactly a quarter, the two exchange signals), 60 MHz, and 75 MHz
// shifted for the SDRAM chip
pll pll(
    .inclk0(CLK12M),
    .c0(clk_ram),
    .c1(clk_sys),
    .c2(clk_emu),
    .c3(clk_sdram),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire [31:0] joystick_0;
wire [31:0] joystick_1;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

wire ps2_kbd_clk_out;
wire ps2_kbd_data_out;
wire ps2_kbd_clk_in;
wire ps2_kbd_data_in;

wire mouse_strobe;
wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;
reg mouse_toggle;
always @(posedge clk_sys)
    if (mouse_strobe)
        mouse_toggle <= ~mouse_toggle;
wire [24:0] ps2_mouse = {mouse_toggle, mouse_y[7:0], mouse_x[7:0], mouse_flags};

// slots: 0 and 1 disks, 2 tape
wire [31:0] disk_lba;
wire [31:0] tape_lba;
wire [2:0] sd_rd;
wire [2:0] sd_wr;
wire [2:0] sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [2:0] img_mounted;
wire [63:0] img_size;
wire [63:0] rtc;
wire own_tape;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(3),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)),
    .PS2DIV(600),
    .PS2BIDIR(1'b1))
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

    .ps2_kbd_clk(ps2_kbd_clk_out),
    .ps2_kbd_data(ps2_kbd_data_out),
    .ps2_kbd_clk_i(ps2_kbd_clk_in),
    .ps2_kbd_data_i(ps2_kbd_data_in),

    .mouse_strobe(mouse_strobe),
    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),

    .sd_sdhc(1'b1),
    .sd_lba(own_tape ? tape_lba : disk_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack_x(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_buff_dout),
    .sd_din(sd_buff_din),
    .sd_dout_strobe(sd_buff_wr),

    .img_mounted(img_mounted),
    .img_size(img_size),

    .joystick_0(joystick_0),
    .joystick_1(joystick_1)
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

// the core wants the time with a flag that toggles once it is complete
reg [63:0] rtc_d;
reg [15:0] rtc_wait;
reg rtc_toggle;
always @(posedge clk_sys) begin
    rtc_d <= rtc;
    if (rtc != rtc_d) begin
        rtc_wait <= 16'hffff;
    end else if (rtc_wait != 16'd0) begin
        rtc_wait <= rtc_wait - 16'd1;
        if (rtc_wait == 16'd1)
            rtc_toggle <= ~rtc_toggle;
    end
end

/////////////////  ROM  ///////////////////////////

// A byte takes the core longer than the io controller needs to send the next one: the FIFO
// takes a whole burst of 512 and empties while the next one is read from the card.
wire rom_download = ioctl_download && ioctl_index[5:0] == 6'd0;
wire ldr_busy;
wire [18:0] ldr_addr;
wire [7:0] ldr_data;
wire ldr_wr;
wire ldr_ack;
wire rom_loaded;

rom_fifo rom_fifo(
    .clk(clk_sys),
    .download(rom_download),
    .wr(ioctl_wr),
    .data(ioctl_dout),

    .busy(ldr_busy),
    .loaded(rom_loaded),
    .ldr_addr(ldr_addr),
    .ldr_data(ldr_data),
    .ldr_wr(ldr_wr),
    .ldr_ack(ldr_ack)
);

/////////////////  RESET  /////////////////////////

// the memory has to run for the first download
reg reset_n = 1'b0;
always @(posedge clk_sys)
    if (rom_download)
        reset_n <= 1'b1;

wire reset = status[0] | buttons[1];

///////////////////   TAPE   ///////////////////

// Taken from PC8801SR.sv: the tape reaches the 8251 as a serial line. An image in the tape
// slot plays while the program runs the motor; without one, the audio input is decoded.
localparam CLK_SYS_HZ = 18_750_000;

wire       cmt_mton;
wire [1:0] cmt_bs;
wire [7:0] cmt_mode;   // 8251 mode written by the CPU

// Port 30h is written in the CPU clock domain. Sample the bits twice before they are used.
reg [2:0] cmt_port30_s1 = 0, cmt_port30_s = 0;
always @(posedge clk_sys) begin
    cmt_port30_s1 <= {cmt_mton, cmt_bs};
    cmt_port30_s  <= cmt_port30_s1;
end

wire tape_motor = cmt_port30_s[2];      // 30h bit3
wire tape_sel   = ~cmt_port30_s[1];     // 30h bit5: 0 selects the cassette, 1 RS-232C
wire tape_1200  = cmt_port30_s[0];      // 30h bit4: 1 = 1200 baud, 0 = 600

wire tape_on  = tape_sel;
wire tape_run = tape_on & tape_motor;

// Tape image playback, SD slot 2 -> 8251 RxD.
wire cmt_rst_n = reset_n & ~reset;

// The frame shape comes from the mode the CPU wrote, so the image is sent the way the
// program expects to receive it.
wire [3:0] cmt_data_bits  = 4'd5 + {2'b0, cmt_mode[5:4]};
wire       cmt_parity_en  = cmt_mode[3];
wire       cmt_parity_odd = ~cmt_mode[2];
// e8251 counts stop bits in halves and its receiver checks only one, so round up.
wire [1:0] cmt_stop_bits  = cmt_mode[1] ? 2'd2 : 2'd1;
// Only the x16 factor is supported: x1 cannot reach 1200 baud with an 11-bit divisor,
// and at x64 the receiver samples at the end of the start bit.
wire cmt_mode_ok = (cmt_mode[7:6] == 2'b10);

// Must match SYSCLK in PC88MiSTer.vhd; CMT_DIV_9600 is the core's own RS-232C divisor.
localparam int CMT_SYSCLK_HZ = CLK_SYS_HZ;
localparam int CMT_OVERSAMP  = 16;
localparam [10:0] CMT_DIV_9600 = 11'(CMT_SYSCLK_HZ/(2*CMT_OVERSAMP*9600) - 1);
localparam [10:0] CMT_DIV_1200 = 11'(CMT_SYSCLK_HZ/(2*CMT_OVERSAMP*1200) - 1);
localparam [10:0] CMT_DIV_600  = 11'(CMT_SYSCLK_HZ/(2*CMT_OVERSAMP*600)  - 1);

// img_mounted can stay high for a while; cmt_file wants a single-clock pulse.
// MiSTer signals an eject with a size of 0. A reset keeps the image in (cmt_file rewinds it).
reg cmt_mnt_d   = 1'b0;
reg cmt_present = 1'b0;
wire cmt_mnt_pulse = img_mounted[2] & ~cmt_mnt_d;
always @(posedge clk_sys) begin
    if (!cmt_rst_n) cmt_mnt_d <= 1'b0;
    else            cmt_mnt_d <= img_mounted[2];
    if (cmt_rst_n && cmt_mnt_pulse) cmt_present <= |img_size;
end

wire cmt_txd, cmt_ser_busy;
wire cmt_play_run = cmt_present & tape_on & tape_motor;

// The serializer finishes the byte it is sending after the motor stops, so the line, the
// rate and the frame shape stay with the image until that frame is out.
wire cmt_line_hold = cmt_play_run | cmt_ser_busy;

// Rate and shape are taken only while no frame is being sent; the CPU may rewrite them at
// any time. A change while frames follow each other waits until the line is idle, so the
// image and the 8251's clock change together.
reg       cmt_baud_hold  = 1'b0;
reg [3:0] cmt_fmt_bits_h = 4'd8;
reg       cmt_fmt_pen_h  = 1'b0;
reg       cmt_fmt_podd_h = 1'b0;
reg [1:0] cmt_fmt_stop_h = 2'd2;
always @(posedge clk_sys) begin
    if (!cmt_rst_n) begin
        cmt_baud_hold  <= 1'b0;
        cmt_fmt_bits_h <= 4'd8;
        cmt_fmt_pen_h  <= 1'b0;
        cmt_fmt_podd_h <= 1'b0;
        cmt_fmt_stop_h <= 2'd2;
    end
    else if (!cmt_ser_busy) begin
        cmt_baud_hold  <= tape_1200;
        cmt_fmt_bits_h <= cmt_data_bits;
        cmt_fmt_pen_h  <= cmt_parity_en;
        cmt_fmt_podd_h <= cmt_parity_odd;
        cmt_fmt_stop_h <= cmt_stop_bits;
    end
end

// No frame starts on the clock the held values change.
wire cmt_cfg_new = (tape_1200 != cmt_baud_hold) | (cmt_data_bits != cmt_fmt_bits_h) |
                   (cmt_parity_en != cmt_fmt_pen_h) | (cmt_parity_odd != cmt_fmt_podd_h) |
                   (cmt_stop_bits != cmt_fmt_stop_h);
wire cmt_run      = cmt_play_run & cmt_mode_ok & ~(~cmt_ser_busy & cmt_cfg_new);

// clocks per bit, minus one: (D+1) x 2 x 16
wire [10:0] cmt_com_div = (cmt_line_hold & cmt_mode_ok) ? (cmt_baud_hold ? CMT_DIV_1200 : CMT_DIV_600)
                                                       : CMT_DIV_9600;
wire [15:0] cmt_div     = ((16'(cmt_com_div) + 16'd1) << 5) - 16'd1;

// The USART clock follows the image while it holds the line, otherwise the ADC tape
// while its motor runs, otherwise the RS-232C rate as before.
wire [1:0] cmt_clk_sel = (cmt_line_hold & cmt_mode_ok) ? (cmt_baud_hold ? 2'b10 : 2'b01)
                       : tape_run                      ? (tape_1200     ? 2'b10 : 2'b01)
                       : 2'b00;

// With no image mounted this is the ADC path exactly as before. A mounted image idles
// at mark, and ejecting it hands the line back to the ADC.
wire cmt_line_mark = cmt_present & tape_on;
wire cmt_rxd = cmt_line_hold ? cmt_txd : cmt_line_mark ? 1'b1 : tape_run ? tape_rxd : 1'b0;

reg [1:0] tape_level;
always @(posedge clk_sys)
    tape_level <= {tape_level[0], TAPE_SOUND};

wire tape_rxd;
cmt_demod #(
    .CLK_HZ(CLK_SYS_HZ))
cmt_demod(
    .clk(clk_sys),
    .reset(1'b0),
    .level(tape_level[1]),
    .rxd(tape_rxd)
);

// one side at a time on the block interface
wire [3:0] dsk_rd;
wire [3:0] dsk_wr;
wire [3:0] dsk_ack;
wire [31:0] cmt_lba;
wire cmt_rd;
wire cmt_ack;
wire own_disk;
wire [4:0] host_rd;
wire [4:0] host_wr;
assign sd_rd = {host_rd[4], host_rd[1:0]};
assign sd_wr = {1'b0, host_wr[1:0]};

cmt_arb cmt_arb(
    .clk(clk_sys),
    .rst_n(cmt_rst_n),

    .dsk_rd(dsk_rd),
    .dsk_wr(dsk_wr),
    .dsk_ack(dsk_ack),

    .tap_rd(cmt_rd),
    .tap_wr(1'b0),
    .tap_ack(cmt_ack),
    .tap_lba(cmt_lba),
    .host_lba(tape_lba),

    .host_rd(host_rd),
    .host_wr(host_wr),
    .host_ack({sd_ack[2], 2'b00, sd_ack[1:0]}),

    .own_disk(own_disk),
    .own_tape(own_tape)
);

cmt_play #(
    .TICK_CLK(CMT_SYSCLK_HZ/4800))
cmt_play(
    .clk(clk_sys),
    .rst_n(cmt_rst_n),

    .run(cmt_run),

    .mounted(cmt_mnt_pulse),
    .img_size(img_size),

    .sd_lba(cmt_lba),
    .sd_rd(cmt_rd),
    .sd_ack(cmt_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_wr(sd_buff_wr & own_tape),

    .div(cmt_div),
    .data_bits(cmt_fmt_bits_h),
    .parity_en(cmt_fmt_pen_h),
    .parity_odd(cmt_fmt_podd_h),
    .stop_bits(cmt_fmt_stop_h),

    .txd(cmt_txd),
    .ser_busy(cmt_ser_busy),
    .ser_load(),

    .is_t88(),
    .eof(),
    .no_file(),
    .carrier(),
    .t88_done(),
    .t88_bad_tag(),
    .t88_speed_1200()
);

///////////////////   CORE   ///////////////////

wire [5:0] joyA = ~{joystick_0[5:4], joystick_0[0], joystick_0[1], joystick_0[2], joystick_0[3]};
wire [5:0] joyB = ~{joystick_1[5:4], joystick_1[0], joystick_1[1], joystick_1[2], joystick_1[3]};

wire disk_led;
wire [7:0] red;
wire [7:0] green;
wire [7:0] blue;
wire hsync;
wire vsync;
wire vid_de;
wire [15:0] audio_left;
wire [15:0] audio_right;

assign SDRAM_CLK = clk_sdram;

PC88MiSTer #(
    .SYSCLK(18750),
    .VIDCLK(75000),
    .RAMCLK(75000),
    // one YM2203, as a mkII SR
    .USE_OPN(3),
    .RAMAWIDTH(22),
    .RAMCAWIDTH(8))
pc88(
    .clk21m(clk_sys),
    .rclk(clk_ram),
    .emuclk(clk_emu),
    .plllocked(pll_locked),

    .sysrtc({rtc_toggle, rtc}),

    .LOADER_ADR(ldr_addr),
    .LOADER_WDAT(ldr_data),
    .LOADER_OE(ldr_busy),
    .LOADER_WR(ldr_wr),
    .LOADER_ACK(ldr_ack),
    .LOADER_DONE(rom_loaded),

    .pMemCke(SDRAM_CKE),
    .pMemCs_n(SDRAM_nCS),
    .pMemRas_n(SDRAM_nRAS),
    .pMemCas_n(SDRAM_nCAS),
    .pMemWe_n(SDRAM_nWE),
    .pMemUdq(SDRAM_DQMH),
    .pMemLdq(SDRAM_DQML),
    .pMemBa1(SDRAM_BA[1]),
    .pMemBa0(SDRAM_BA[0]),
    .pMemAdr(SDRAM_A),
    .pMemDat(SDRAM_DQ),

    .pPs2Clkin(ps2_kbd_clk_out),
    .pPs2Clkout(ps2_kbd_clk_in),
    .pPs2Datin(ps2_kbd_data_out),
    .pPs2Datout(ps2_kbd_data_in),

    .ps2_mouse(ps2_mouse),

    .pJoyA(joyA),
    .pJoyB(joyB),
    .pStrA(),
    .pStrB(),

    .mist_mounted({2'b00, img_mounted[1:0]}),
    .mist_readonly(4'd0),
    .mist_imgsize(img_size),
    .mist_lba(disk_lba),
    .mist_rd(dsk_rd),
    .mist_wr(dsk_wr),
    .mist_ack({dsk_ack[3:2], |dsk_ack[1:0], |dsk_ack[1:0]}),
    .mist_buffaddr(sd_buff_addr),
    .mist_buffdout(sd_buff_dout),
    .mist_buffdin(sd_buff_din),
    .mist_buffwr(sd_buff_wr & own_disk),

    .cmt_mton(cmt_mton),
    .cmt_bs(cmt_bs),
    .cmt_clk_sel(cmt_clk_sel),
    .cmt_mode(cmt_mode),

    .pFd_sync(status[16:15]),

    .pLed(disk_led),
    .pDip({status[9], 2'b00, status[13], status[12], status[11], 1'b1, ~status[10], ~status[8:7]}),
    // 31 kHz video, no sound board, mouse
    .pCoreConfig({2'b00, 2'b00, status[20]}),
    .pPsw(2'b11),
    .pMonDbus(),

    .pVideoR(red),
    .pVideoG(green),
    .pVideoB(blue),
    .pVideoHS(hsync),
    .pVideoVS(vsync),
    .pVideoEn(vid_de),
    .pVideoClk(),
    .pVideo24k(),

    .pSndL(audio_left),
    .pSndR(audio_right),

    .pCOM_TxD(),
    .pCOM_RxD(cmt_rxd),
    .pCOM_CTS(1'b1),
    .pCOM_RTS(),

    .rstn(reset_n & ~reset)
);

///////////////////   VIDEO   ///////////////////

// the OSD counts its lines from the vertical blanking
wire vblank;

vblank_gen #(
    .LINE(2400))
vblank_gen(
    .clk(clk_ram),
    .de(vid_de),
    .vblank(vblank)
);

// 640x400 at 31 kHz, three clocks per pixel: nothing to double
mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_ram),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(red[7:4]),
    .G(green[7:4]),
    .B(blue[7:4]),
    .HBlank(~vid_de),
    .VBlank(vblank),
    .HSync(hsync),
    .VSync(vsync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd2),
    .scandoubler_disable(1'b1),
    .no_csync(1'b1),
    .scanlines(status[4:3]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd18_750_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_left),
    .right_chan(audio_right)
);
`endif

endmodule
