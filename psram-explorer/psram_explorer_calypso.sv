//============================================================================
//
//  PSRAM explorer for the Calypso powerpack (ESP-PSRAM64H / APS6404L, QPI)
//
//  The PSRAM clock is changed at run time (1296 MHz / k, 72 to 162 MHz).
//  At every clock the read capture point is swept in 96 ps steps and the
//  window that reads back right (the eye) is shown; then the whole chip is
//  written and read back continuously at the middle of the eye, with the
//  CE# high time, burst length and data pattern chosen in the OSD.
//
//  Based on psram-test (Manuel Teira) and PSRAMTest_MiSTer_ch96 (Shaeon).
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

module psram_explorer_calypso(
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

    inout [3:0] PSRAM_SIO,
    output PSRAM_CE,
    output PSRAM_CLK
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
parameter CONF_STR = {
    "PSRAMEXPLORER;;",
    "T3,Clock up;",
    "T4,Clock down;",
    "T5,Clock 108 MHz;",
    `SEP
    "OAC,CE high,3 clk,2 clk,1 clk,4 clk,6 clk,8 clk,16 clk,32 clk;",
    "ODE,Burst,1 word,4 words,16 words;",
    "OGI,CLK low,50%,-0.8 ns,-1.5 ns,+0.8 ns,+1.5 ns;",
    "OLM,Bus in read wait,Drive 0,Float,Drive 1;",
    "ON,VGA pins,Quiet,Toggling;",
    `SEP
    "T6,Capture later;",
    "T7,Capture earlier;",
    "T8,Capture at eye middle;",
    "T1,Recalibrate;",
    "T2,Restart test;",
    "-;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

// unused board parts
assign SDRAM_A = 13'd0;
assign SDRAM_DQ = 16'hZZZZ;
assign SDRAM_DQML = 1'b1;
assign SDRAM_DQMH = 1'b1;
assign SDRAM_nWE = 1'b1;
assign SDRAM_nCAS = 1'b1;
assign SDRAM_nRAS = 1'b1;
assign SDRAM_nCS = 1'b1;
assign SDRAM_BA = 2'd0;
assign SDRAM_CLK = 1'b0;
assign SDRAM_CKE = 1'b0;

`ifdef I2S_AUDIO
assign I2S_BCK = 1'b0;
assign I2S_LRCK = 1'b0;
assign I2S_DATA = 1'b0;
`endif

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire sys_locked;

pll_sys pll_sys(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .locked(sys_locked)
);

wire clk_mem;
wire clk_cap;
wire clk_pin;
wire mem_locked;
wire pll_areset;
wire scanclkena;
wire scandata;
wire scandataout;
wire configupdate;
wire scandone;
wire [2:0] phasecounterselect;
wire phaseupdown;
wire phasestep;
wire phasedone;

pll_mem pll_mem(
    .inclk0(CLK12M),
    .areset(pll_areset),
    .c0(clk_mem),
    .c1(clk_cap),
    .c2(clk_pin),
    .locked(mem_locked),

    .scanclk(CLK12M),
    .scanclkena(scanclkena),
    .scandata(scandata),
    .scandataout(scandataout),
    .configupdate(configupdate),
    .scandone(scandone),

    .phasecounterselect(phasecounterselect),
    .phaseupdown(phaseupdown),
    .phasestep(phasestep),
    .phasedone(phasedone)
);

/////////////////  IO  ///////////////////////////

wire [63:0] status;
wire [1:0] buttons;
wire [31:0] joy0;
wire [31:0] joy1;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;
wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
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

    .joystick_0(joy0),
    .joystick_1(joy1)
);

// no downloads: data_io answers the io controller on SS2 (SPI_DO would
// otherwise float while it polls)
wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;

data_io data_io(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
    .SPI_SS4(SPI_SS4),
    .SPI_DI(SPI_DI),
    .SPI_DO(SPI_DO),
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

/////////////////  SETTINGS  //////////////////////

// clocks: VCO 12 MHz * m (1296, 1200 or 1152 MHz) / k
//   index  MHz    m    k   vco
//     0   144.0  108   9   0
//     1   133.3  100   9   1
//     2   128.0   96   9   2
//     3   120.0  100  10   1
//     4   108.0  108  12   0   (default)
//     5   100.0  100  12   1
//     6    96.0   96  12   2
//     7    86.4  108  15   0
//     8    80.0  100  15   1
//     9    72.0  108  18   0
localparam [3:0] FIDX_DEF = 4'd4;
localparam [3:0] FIDX_MAX = 4'd9;
localparam [3:0] FIDX_NONE = 4'hF;

// {m, k, vco, requested MHz in BCD tenths}
function automatic [29:0] clk_tab(input [3:0] i);
    case (i)
    4'd0: clk_tab = {7'd108, 5'd9, 2'd0, 16'h1440};
    4'd1: clk_tab = {7'd100, 5'd9, 2'd1, 16'h1333};
    4'd2: clk_tab = {7'd96, 5'd9, 2'd2, 16'h1280};
    4'd3: clk_tab = {7'd100, 5'd10, 2'd1, 16'h1200};
    4'd4: clk_tab = {7'd108, 5'd12, 2'd0, 16'h1080};
    4'd5: clk_tab = {7'd100, 5'd12, 2'd1, 16'h1000};
    4'd6: clk_tab = {7'd96, 5'd12, 2'd2, 16'h0960};
    4'd7: clk_tab = {7'd108, 5'd15, 2'd0, 16'h0864};
    4'd8: clk_tab = {7'd100, 5'd15, 2'd1, 16'h0800};
    default: clk_tab = {7'd108, 5'd18, 2'd0, 16'h0720};
    endcase
endfunction

reg [5:0] s_gap;
always @(*) begin
    case (status[12:10])
    3'd0: s_gap = 6'd3;
    3'd1: s_gap = 6'd2;
    3'd2: s_gap = 6'd1;
    3'd3: s_gap = 6'd4;
    3'd4: s_gap = 6'd6;
    3'd5: s_gap = 6'd8;
    3'd6: s_gap = 6'd16;
    default: s_gap = 6'd32;
    endcase
end
wire [4:0] s_bl = status[14:13] == 2'd0 ? 5'd1 : status[14:13] == 2'd1 ? 5'd4 : 5'd16;
// PSRAM_CLK low time (C2 high time) in VCO cycles (0.77 ns) from 50%
wire signed [2:0] s_duty = status[18:16] == 3'd1 ? -3'sd1 : status[18:16] == 3'd2 ? -3'sd2 :
                           status[18:16] == 3'd3 ? 3'sd1 : status[18:16] == 3'd4 ? 3'sd2 : 3'sd0;

reg [3:0] fidx = FIDX_DEF;
reg [3:0] f_req = FIDX_NONE;         // clock programmed (none: power up)
wire [29:0] f_req_t = clk_tab(f_req);
reg cfg_req = 1'b0;
reg signed [2:0] duty_req = 3'sd0;
reg [1:0] pdrv_req = 2'd1;
// SIO in the read wait cycles: 1 drive 0 (default), 0 float, 2 drive 1
wire [1:0] s_pdrv = status[22:21] == 2'd0 ? 2'd1 : status[22:21] == 2'd1 ? 2'd0 : 2'd2;
reg signed [7:0] offset = 8'sd0;
reg recal = 1'b0;
reg restart = 1'b0;

reg [8:0] old_st;
reg [3:0] old_joy;

wire key_up = key_strobe && key_pressed && key_code == 8'h75;
wire key_down = key_strobe && key_pressed && key_code == 8'h72;
wire key_left = key_strobe && key_pressed && key_code == 8'h6b;
wire key_right = key_strobe && key_pressed && key_code == 8'h74;
wire key_r = key_strobe && key_pressed && key_code == 8'h2d;          // R: recalibrate
wire [3:0] joy = joy0[3:0] | joy1[3:0];   // right, left, down, up
wire [8:0] st_rise = status[8:0] & ~old_st;

always @(posedge clk_sys) begin
    old_st <= status[8:0];
    old_joy <= joy;

    if ((st_rise[3] || key_up || (joy[3] & ~old_joy[3])) && fidx != 4'd0) begin
        fidx <= fidx - 1'd1;
    end else if ((st_rise[4] || key_down || (joy[2] & ~old_joy[2])) && fidx != FIDX_MAX) begin
        fidx <= fidx + 1'd1;
    end else if (st_rise[5]) begin
        fidx <= FIDX_DEF;
    end

    if ((st_rise[6] || key_right || (joy[0] & ~old_joy[0])) && offset != 8'sd127) begin
        offset <= offset + 8'sd1;
    end else if ((st_rise[7] || key_left || (joy[1] & ~old_joy[1])) && offset != -8'sd127) begin
        offset <= offset - 8'sd1;
    end else if (st_rise[8]) begin
        offset <= 8'sd0;
    end

    if (st_rise[1] || key_r) recal <= ~recal;
    if (st_rise[2]) restart <= ~restart;
end

// a new clock: reprogram the PLL (the tester is held in reset meanwhile)
wire cfg_ack;
wire cfg_err;
reg [1:0] cfg_ack_s;
wire pll_busy = cfg_req != cfg_ack_s[1];

// the first programming (and eye scan) waits ~2.7 s after the PLL locks:
// right after the core is loaded the io controller is busy on SPI and the
// first eye scan comes out with errors everywhere
reg [26:0] pup_cnt = 27'd0;
wire pup_done = pup_cnt[26];
always @(posedge clk_sys) if (!pup_done && mem_locked) pup_cnt <= pup_cnt + 1'd1;

wire [2:0] cal_st;
reg [2:0] d_cal_st;
always @(posedge clk_sys) begin
    cfg_ack_s <= {cfg_ack_s[0], cfg_ack};
    if (!pll_busy && pup_done && (f_req != fidx || duty_req != s_duty || pdrv_req != s_pdrv)) begin
        f_req <= fidx;
        duty_req <= s_duty;
        pdrv_req <= s_pdrv;
        cfg_req <= ~cfg_req;
    end
end

// clock running now (static while the tester runs)
reg [4:0] k_cur = 5'd12;
reg [1:0] vco_cur = 2'd0;
reg [15:0] rq_cur = 16'h1080;
always @(posedge clk_sys) begin
    if (!pll_busy && f_req != FIDX_NONE) begin
        k_cur <= f_req_t[22:18];
        vco_cur <= f_req_t[17:16];
        rq_cur <= f_req_t[15:0];
    end
end

wire step_req;
wire step_ack;

pll_ctrl pll_ctrl(
    .clk(CLK12M),

    .m(f_req_t[29:23]),
    .k(f_req_t[22:18]),
    .duty(duty_req),
    .cfg_req(cfg_req),
    .cfg_ack(cfg_ack),
    .cfg_err(cfg_err),

    .step_req(step_req),
    .step_ack(step_ack),

    .pll_areset(pll_areset),
    .scanclkena(scanclkena),
    .scandata(scandata),
    .scandataout(scandataout),
    .configupdate(configupdate),
    .scandone(scandone),
    .phasecounterselect(phasecounterselect),
    .phaseupdown(phaseupdown),
    .phasestep(phasestep),
    .phasedone(phasedone),
    .locked(mem_locked)
);

/////////////////  RESET  /////////////////////////

wire reset = status[0] | buttons[1];

// PSRAM side: while the PLL is reprogrammed or unlocked (async assert,
// sync release)
wire mem_init = pll_busy | f_req == FIDX_NONE | ~mem_locked | reset;
reg [2:0] mem_rst_sr = 3'b111;
always @(posedge clk_mem or posedge mem_init) begin
    if (mem_init) begin
        mem_rst_sr <= 3'b111;
    end else begin
        mem_rst_sr <= {mem_rst_sr[1:0], 1'b0};
    end
end
wire mem_rst = mem_rst_sr[2];

///////////////////   CORE   ///////////////////

// PSRAM_CLK = clk_pin inverted, clk_pin = clk_mem 1.54 ns later: the chip
// samples SIO half a period plus 1.54 ns after the FPGA drives it, and SIO
// never switches together with a PSRAM_CLK edge
altddio_out #(
    .width(1))
psram_clk_ddio(
    .datain_h(1'b0),
    .datain_l(1'b1),
    .outclock(clk_pin),
    .dataout(PSRAM_CLK),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .oe_out(),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

wire q_ready;
wire q_idle;
wire q_req;
wire q_we;
wire [21:0] q_waddr;
wire q_take;
wire [15:0] q_wdata;
wire q_wnext;
wire [15:0] q_rdata;
wire q_rvalid;
wire [5:0] q_gap;
wire [1:0] q_lat;
wire [1:0] q_csel;
wire [4:0] q_bl;

// bus in the read wait cycles: changed only with the PLL reprogramming,
// which holds the controller in reset
reg [1:0] q_pdrv_s;
reg [1:0] q_pdrv;
always @(posedge clk_mem) begin
    q_pdrv_s <= pdrv_req;
    q_pdrv <= q_pdrv_s;
end

psram_qpi psram(
    .clk(clk_mem),
    .clk_cap(clk_cap),
    .rst(mem_rst),

    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),

    .gap(q_gap),
    .lat(q_lat),
    .csel(q_csel),
    .bl(q_bl),
    .pdrv(q_pdrv),

    .ready(q_ready),
    .req(q_req),
    .we(q_we),
    .waddr(q_waddr),
    .take(q_take),
    .wdata(q_wdata),
    .wnext(q_wnext),
    .rdata(q_rdata),
    .rvalid(q_rvalid),
    .idle(q_idle)
);

wire eye_we;
wire [9:0] eye_waddr;
wire [1:0] eye_wdata;
wire [9:0] npts;
wire [9:0] eye_start;
wire [9:0] eye_len;
wire [9:0] cap_pt;
wire test_rd;
wire [7:0] progress;
wire [31:0] passes;
wire [31:0] errors;
wire [31:0] last_errors;
wire [15:0] badbits;
wire have_err;
wire [21:0] first_addr;
wire [15:0] first_exp;
wire [15:0] first_got;
wire [31:0] first_pass;

psram_tester tester(
    .clk(clk_mem),
    .rst(mem_rst),

    .k(k_cur),

    .s_gap(s_gap),
    .s_bl(s_bl),
    .s_offset(offset),
    .s_recal(recal),
    .s_restart(restart),

    .ready(q_ready),
    .idle(q_idle),
    .req(q_req),
    .we(q_we),
    .waddr(q_waddr),
    .take(q_take),
    .wdata(q_wdata),
    .wnext(q_wnext),
    .rdata(q_rdata),
    .rvalid(q_rvalid),
    .gap(q_gap),
    .lat(q_lat),
    .csel(q_csel),
    .bl(q_bl),

    .step_req(step_req),
    .step_ack(step_ack),

    .eye_we(eye_we),
    .eye_addr(eye_waddr),
    .eye_data(eye_wdata),

    .cal_st(cal_st),
    .npts(npts),
    .eye_start(eye_start),
    .eye_len(eye_len),
    .cap_pt(cap_pt),
    .test_rd(test_rd),
    .progress(progress),
    .passes(passes),
    .errors(errors),
    .last_errors(last_errors),
    .badbits(badbits),
    .have_err(have_err),
    .first_addr(first_addr),
    .first_exp(first_exp),
    .first_got(first_got),
    .first_pass(first_pass)
);

// eye RAM: written by the tester, read by the screen
reg [1:0] eye_ram [0:1023];
reg [1:0] eye_q;
wire [9:0] eye_raddr;
always @(posedge clk_mem) if (eye_we) eye_ram[eye_waddr] <= eye_wdata;
always @(posedge clk_sys) eye_q <= eye_ram[eye_raddr];

// results into clk_sys: display only (a torn value lasts one frame)
reg [9:0] d_npts;
reg [9:0] d_eye_start;
reg [9:0] d_eye_len;
reg [9:0] d_cap_pt;
reg d_test_rd;
reg [7:0] d_progress;
reg [31:0] d_passes;
reg [31:0] d_errors;
reg [31:0] d_last_errors;
reg [15:0] d_badbits;
reg [21:0] d_first_addr;
reg [15:0] d_first_exp;
reg [15:0] d_first_got;
reg [31:0] d_first_pass;
reg d_cfg_err;
reg d_have_err;

always @(posedge clk_sys) begin
    d_cal_st <= cal_st;
    d_npts <= npts;
    d_eye_start <= eye_start;
    d_eye_len <= eye_len;
    d_cap_pt <= cap_pt;
    d_test_rd <= test_rd;
    d_progress <= progress;
    d_passes <= passes;
    d_errors <= errors;
    d_last_errors <= last_errors;
    d_badbits <= badbits;
    d_first_addr <= first_addr;
    d_first_exp <= first_exp;
    d_first_got <= first_got;
    d_first_pass <= first_pass;
    d_cfg_err <= cfg_err;
    d_have_err <= have_err;
end

// PSRAM clock measured against clk_sys (1 ms windows)
wire [15:0] mhz_bcd;

freq_meter #(
    .WINDOW(25200))
freq_meter(
    .ref_clk(clk_sys),
    .clk(clk_mem),
    .bcd(mhz_bcd)
);

///////////////////   VIDEO   ///////////////////

wire hs;
wire vs;
wire hblank;
wire vblank;
wire [7:0] r;
wire [7:0] g;
wire [7:0] b;

screen screen(
    .clk(clk_sys),

    .k(k_cur),
    .vco(vco_cur),
    .rq(rq_cur),
    .mhz_bcd(mhz_bcd),
    .gap(s_gap),
    .bl(s_bl),
    .pll_err(d_cfg_err),
    .cal_st(d_cal_st),
    .npts(d_npts),
    .eye_start(d_eye_start),
    .eye_len(d_eye_len),
    .cap_pt(d_cap_pt),
    .offset(offset),
    .test_rd(d_test_rd),
    .progress(d_progress),
    .passes(d_passes),
    .errors(d_errors),
    .last_errors(d_last_errors),
    .badbits(d_badbits),
    .have_err(d_have_err),
    .first_addr(d_first_addr),
    .first_exp(d_first_exp),
    .first_got(d_first_got),
    .first_pass(d_first_pass),

    .eye_addr(eye_raddr),
    .eye_q(eye_q),

    .hs(hs),
    .vs(vs),
    .hblank(hblank),
    .vblank(vblank),
    .r(r),
    .g(g),
    .b(b)
);

// VGA colour pins as noise for the PSRAM: all of them switch every pixel, as the dithered
// grey of a desktop. Always during the eye scan, and one frame of two in the test, so the
// screen and the OSD can still be read
wire [VGA_BITS*3-1:0] vga_rgb;
reg noise_frame = 1'b0;
reg noise_vb = 1'b0;
reg noise_on = 1'b0;
reg noise_t = 1'b0;
always @(posedge clk_sys) begin
    noise_vb <= vblank;
    if (vblank & ~noise_vb)
        noise_frame <= ~noise_frame;
    noise_t <= ~noise_t;
    noise_on <= status[23] & ~hblank & ~vblank & (noise_frame | d_cal_st == 3'd1);
end
assign {VGA_R, VGA_G, VGA_B} = noise_on ? {(VGA_BITS*3){noise_t}} : vga_rgb;

mist_video #(
    .COLOR_DEPTH(8),
    .SD_HCNT_WIDTH(11),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b010),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(r),
    .G(g),
    .B(b),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hs),
    .VSync(vs),
    .VGA_R(vga_rgb[VGA_BITS*3-1:VGA_BITS*2]),
    .VGA_G(vga_rgb[VGA_BITS*2-1:VGA_BITS]),
    .VGA_B(vga_rgb[VGA_BITS-1:0]),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync),
    .scanlines(2'b00),
    .ypbpr(ypbpr)
);

// LEDs (lit = 1): 0 test running, 1 errors (blinks), 2 no eye / PLL error
reg [23:0] led_cnt;
always @(posedge clk_sys) led_cnt <= led_cnt + 1'd1;

assign LED[0] = d_cal_st == 3'd2;
assign LED[1] = d_errors != 32'd0 && led_cnt[23];
assign LED[2] = d_cal_st == 3'd3 || d_cfg_err;
assign LED[7:3] = 5'd0;

endmodule
