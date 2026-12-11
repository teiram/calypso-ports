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

module psram_calypso(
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

`ifdef USE_AUDIO_IN
localparam bit USE_AUDIO_IN = 1;
wire TAPE_SOUND=AUDIO_IN;
`else
localparam bit USE_AUDIO_IN = 0;
wire TAPE_SOUND=1'b1;
`endif

`include "build_id.v" 
localparam CONF_STR = {
    "PSRAM;;",
    "O1,SDRAM pins,Quiet,Toggling;",
    "O67,VGA pins,Quiet,Toggling,In writes,In reads;",
    "O9A,VGA switch at,Rise,Fall,Rise 2 steps,Fall 2 steps;",
    "O8,LEDs 2-5,Phases,Data lines;",
    "O23,Data,Random,F0F0,FF00;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};


wire clk_sys /* synthesis keep */;
wire clk_mem /* synthesis keep */;
wire clk_psram;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_mem),
    .c2(clk_psram),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joy0, joy1;
wire scandoubler_disable;
wire ypbpr;
wire no_csync;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [10:0] ps2_key = {key_strobe, key_pressed, key_extended, key_code}; 


user_io #(
    .STRLEN($size(CONF_STR)>>3),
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

wire reset =  status[0] | buttons[1] | ~pll_locked;

wire hblank, vblank;
wire [9:0] row;
wire hsync, vsync;

vga vga(
    .clk36m(clk_sys),
    .reset(reset),
    
    .col(),
    .row(row),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank)
);

// LED[0] progress, LED[1] reading, errors: LED[2] single reads, LED[3] bursts,
// LED[4] mixed reads and writes, LED[7:5] passes. Or LED[5:2] the data lines that failed
wire in_fill;
wire in_reads;
wire [3:0] bad_lines;
wire [2:0] phase_err;
wire [2:0] passes;
wire [21:0] psram_addr;
wire [15:0] psram_din;
wire [15:0] psram_dout;
wire [1:0] psram_wtbt;
wire [5:0] psram_rlen;
wire psram_rd;
wire psram_we;
wire psram_ready;
wire psram_dvalid;

// a new pattern restarts the test
reg [1:0] pattern_s = 2'b00;
reg [1:0] pattern = 2'b00;
reg test_reset = 1'b1;
always @(posedge clk_mem) begin
    pattern_s <= status[3:2];
    pattern <= pattern_s;
    test_reset <= reset | (pattern != pattern_s);
end

psram_check psram_check(
    .clk(clk_mem),
    .reset(test_reset),
    .pattern(pattern),

    .addr(psram_addr),
    .din(psram_din),
    .wtbt(psram_wtbt),
    .rlen(psram_rlen),
    .rd(psram_rd),
    .we(psram_we),
    .dout(psram_dout),
    .dvalid(psram_dvalid),
    .ready(psram_ready),

    .reading(LED[1]),
    .in_fill(in_fill),
    .in_reads(in_reads),
    .bad_lines(bad_lines),
    .progress(LED[0]),
    .passes(passes),
    .single_err(phase_err[0]),
    .burst_err(phase_err[1]),
    .mixed_err(phase_err[2])
);
assign LED[7:2] = status[8] ? {passes[1:0], bad_lines} : {passes, phase_err};

psram #(
    .MHZ(108),
    .MAX_BURST(32))
psram(
    .clk(clk_mem),
    .init(reset),

    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),

    .addr({psram_addr, 1'b0}),
    .din(psram_din),
    .dout(psram_dout),
    .wtbt(psram_wtbt),
    .rd(psram_rd),
    .we(psram_we),
    .ready(psram_ready),
    .rlen(psram_rlen),
    .dvalid(psram_dvalid)
);

// SDRAM pins: random data at 54 MHz with the chip deselected, as noise
reg [1:0] noise_en = 2'b00;
reg noise_ce = 1'b0;
reg [31:0] noise = 32'h1;
always @(posedge clk_mem) begin
    noise_en <= {noise_en[0], status[1]};
    noise_ce <= ~noise_ce;
    if (noise_ce & noise_en[1])
        noise <= {noise[28:0], noise[31:29] ^ noise[21:19] ^ noise[3:1] ^ noise[2:0]};
end
assign SDRAM_DQ = noise[15:0];
assign SDRAM_A = noise[28:16];
assign SDRAM_CLK = noise_ce & noise_en[1];
assign SDRAM_CKE = 1'b1;
assign SDRAM_nCS = 1'b1;
assign SDRAM_nRAS = 1'b1;
assign SDRAM_nCAS = 1'b1;
assign SDRAM_nWE = 1'b1;
assign SDRAM_DQML = 1'b1;
assign SDRAM_DQMH = 1'b1;
assign SDRAM_BA = 2'b00;

// VGA colour pins: all of them switch every pixel (18 MHz), as the dithered grey of a
// desktop, above and below the OSD
reg vga_t = 1'b0;
reg [3*VGA_BITS-1:0] vga_noise;
wire [3*VGA_BITS-1:0] vga_rgb;
reg [1:0] in_fill_s;
reg [1:0] in_reads_s;
always @(posedge clk_sys) begin
    in_fill_s <= {in_fill_s[0], in_fill};
    in_reads_s <= {in_reads_s[0], in_reads};
end
wire vga_en = status[7:6] == 2'd1 || (status[7:6] == 2'd2 && in_fill_s[1]) || (status[7:6] == 2'd3 && in_reads_s[1]);
wire vga_toggle = vga_en & ~hblank & ~vblank & (row < 10'd150 || row > 10'd450);
reg vga_sel = 1'b0;
always @(posedge clk_sys) begin
    vga_t <= ~vga_t;
    vga_sel <= vga_toggle;
    vga_noise <= {(3*VGA_BITS){vga_t}};
end

// The colour pins switch from the I/O cells on a chosen edge of the PSRAM clock, all at once
// or half of them one clock later. The PSRAM is sampled on the rising edge.
reg vga_tog = 1'b0;
reg [3*VGA_BITS-1:0] vga_out;
always @(posedge clk_sys) begin
    vga_tog <= ~vga_tog;
    vga_out <= vga_sel ? vga_noise : vga_rgb;
end

reg [1:0] vga_tog_s;
reg [1:0] edge_s;
reg [1:0] edge_sel;
reg [3*VGA_BITS-1:0] vga_m;
reg [3*VGA_BITS-1:0] vga_m1;
localparam [3*VGA_BITS-1:0] LATE = {(3*VGA_BITS/2){2'b10}};
wire [3*VGA_BITS-1:0] vga_new = edge_sel[1] ? (vga_m1 & LATE) | (vga_m & ~LATE) : vga_m;
reg [3*VGA_BITS-1:0] vga_h;
reg [3*VGA_BITS-1:0] vga_l;
always @(posedge clk_mem) begin
    edge_s <= status[10:9];
    edge_sel <= edge_s;
    // vga_out changed two clocks before
    vga_tog_s <= {vga_tog_s[0], vga_tog};
    if (vga_tog_s[0] != vga_tog_s[1])
        vga_m <= vga_out;
    vga_m1 <= vga_m;
    vga_l <= vga_new;
    vga_h <= edge_sel[0] ? vga_l : vga_new;
end

altddio_out #(
    .width(3*VGA_BITS))
vga_ddio(
    .datain_h(vga_h),
    .datain_l(vga_l),
    .outclock(clk_mem),
    .dataout({VGA_R, VGA_G, VGA_B}),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .oe_out(),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

mist_video #(
    .COLOR_DEPTH(8),
    .SD_HCNT_WIDTH(11),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(),
    .G(),
    .B(),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync),
    .VSync(vsync),
    .VGA_R(vga_rgb[3*VGA_BITS-1:2*VGA_BITS]),
    .VGA_G(vga_rgb[2*VGA_BITS-1:VGA_BITS]),
    .VGA_B(vga_rgb[VGA_BITS-1:0]),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd7),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync),
    .scanlines(status[5:4]),
    .ypbpr(ypbpr)
);


endmodule
