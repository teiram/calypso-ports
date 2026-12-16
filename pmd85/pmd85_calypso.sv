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

module pmd85_calypso(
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
assign LED[1] = beeper; // yellow in the computer
assign LED[2] = red_led;
assign LED[3] = tape_playing;
assign LED[7:4] = 4'd0;

`include "build_id.v"
localparam CONF_STR = {
    "PMD85;;",
    `SEP
    "F1,RMMROM,Load ROM Pack;",
    "TE,Remove ROM Pack;",
    "F2,PTPPMDTAP,Load Tape;",
    "TA,Rewind Tape;",
    "OB,Tape Input,File,Line;",
    "OC,Tape Motor,Auto,Always On;",
    "OD,Tape Audio,Off,On;",
    `SEP
    "O12,Video,Green,TV,RGB,ColorACE;",
    "O78,Scanlines,Off,25%,50%,75%;",
    `SEP
    "O3,Sound,Beeper,Beeper + MIF85 on K2;",
    "O45,Joystick,None,K3,K4,K3 + K4;",
    "O6,Mouse,None,K2;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 36.86 MHz, 18 times the CPU and 6 times the dot clock
wire clk_sdram; // 73.71 MHz
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .locked(pll_locked)
);

// 8 MHz for the SAA1099, 36.857 * 28/129
reg ce_8m;
reg [7:0] ce_cnt;

always @(posedge clk_sys) begin
    ce_8m <= ce_cnt >= 8'd101;
    ce_cnt <= ce_cnt >= 8'd101 ? ce_cnt - 8'd101 : ce_cnt + 8'd28;
end

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joy0;
wire [31:0] joy1;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [7:0] ioctl_dout;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire mouse_strobe;
wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(1),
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

    .sd_rd(1'b0),
    .sd_wr(1'b0),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .mouse_strobe(mouse_strobe),
    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),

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

    .clkref_n(1'b0),
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_dout(ioctl_dout)
);

/////////////////  RESET  /////////////////////////

// PMD85.ROM comes with index 0
wire pack_load = ioctl_download & ioctl_index[5:0] < 6'd2;
wire tape_load = ioctl_download & ioctl_index[5:0] == 6'd2;
wire reset = status[0] | buttons[1] | ~pll_locked | pack_load | status[14];

/////////////////  MEMORY  ////////////////////////

wire [22:0] sdram_addr;
wire [15:0] sdram_dout;
wire [7:0] sdram_din;
wire sdram_rd;
wire sdram_we;
wire sdram_ready;

assign SDRAM_CLK = clk_sdram;

sdram sdram(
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

    .init(~pll_locked),
    .clk(clk_sdram),

    .wtbt(2'b00),
    .addr(sdram_addr),
    .rd(sdram_rd),
    .dout(sdram_dout),
    .din({8'd0, sdram_din}),
    .we(sdram_we),
    .ready(sdram_ready)
);

// up to 64 KB of ROM pack, empty sockets read FF
reg old_pack_load;
reg [16:0] pack_size;
reg pack_wr;
reg [22:0] pack_waddr;
reg [7:0] pack_din;

initial pack_size = 17'd0;

always @(posedge clk_sys) begin
    old_pack_load <= pack_load;
    pack_wr <= 1'b0;
    if ((pack_load & ~old_pack_load) | status[14]) begin
        pack_size <= 17'd0;
    end else if (pack_load & ioctl_wr & ~pack_size[16]) begin
        pack_wr <= 1'b1;
        pack_waddr <= {7'd1, pack_size[15:0]};
        pack_din <= ioctl_dout;
        pack_size <= pack_size + 17'd1;
    end
end

wire mem_rd;
wire mem_wr;
wire [15:0] mem_addr;
wire [7:0] mem_din;
wire [7:0] mem_dout;
wire pack_rd;
wire [15:0] pack_addr;
wire [7:0] pack_dout;
wire tape_rd;
wire [22:0] tape_addr;
wire [7:0] tape_dout;
wire tape_valid;
wire tape_wr;
wire [22:0] tape_waddr;
wire [7:0] tape_din;

memory memory(
    .clk(clk_sys),
    .reset(~pll_locked),

    .cpu_rd(mem_rd),
    .cpu_wr(mem_wr),
    .cpu_addr(mem_addr),
    .cpu_din(mem_din),
    .cpu_dout(mem_dout),

    .rom_rd(pack_rd),
    .rom_addr(pack_addr),
    .rom_dout(pack_dout),

    .tape_rd(tape_rd),
    .tape_addr(tape_addr),
    .tape_dout(tape_dout),
    .tape_valid(tape_valid),

    .load_wr(pack_wr | tape_wr),
    .load_addr(pack_wr ? pack_waddr : tape_waddr),
    .load_din(pack_wr ? pack_din : tape_din),

    .sdram_addr(sdram_addr),
    .sdram_din(sdram_din),
    .sdram_dout(sdram_dout[7:0]),
    .sdram_rd(sdram_rd),
    .sdram_we(sdram_we),
    .sdram_ready(sdram_ready)
);

/////////////////  TAPE  //////////////////////////

wire tape_playing;
wire tape_level;
wire tape_poll;
wire tape_out;
wire kb_scan;
reg [2:0] line;

always @(posedge clk_sys)
    line <= {line[1:0], TAPE_SOUND};

tape tape(
    .clk(clk_sys),
    .reset(reset),

    .download(tape_load),
    .wr(ioctl_wr),
    .din(ioctl_dout),

    .rewind(status[10]),
    .always_on(status[12]),
    .poll(tape_poll),
    .keyboard(kb_scan),

    .load_wr(tape_wr),
    .load_addr(tape_waddr),
    .load_din(tape_din),

    .mem_rd(tape_rd),
    .mem_addr(tape_addr),
    .mem_dout(tape_dout),
    .mem_valid(tape_valid),

    .playing(tape_playing),
    .level(tape_level)
);

///////////////////   CORE   ///////////////////

wire [3:0] kb_column;
wire [7:0] kb_keys;

keyboard keyboard(
    .clk(clk_sys),
    .reset(reset),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .column(kb_column),
    .keys(kb_keys)
);

wire [4:0] joy_a = {|joy0[7:4], joy0[3:0]};
wire [4:0] joy_b = {|joy1[7:4], joy1[3:0]};
wire both_joys = &status[5:4];

wire beeper;
wire red_led;
wire [7:0] mif85_l;
wire [7:0] mif85_r;
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [7:0] red;
wire [7:0] green;
wire [7:0] blue;

machine machine(
    .clk(clk_sys),
    .ce_8m(ce_8m),
    .reset(reset),

    .mem_rd(mem_rd),
    .mem_wr(mem_wr),
    .addr(mem_addr),
    .mem_din(mem_din),
    .mem_dout(mem_dout),

    .pack_rd(pack_rd),
    .pack_addr(pack_addr),
    .pack_dout({1'b0, pack_addr} < pack_size ? pack_dout : 8'hff),

    .kb_column(kb_column),
    .kb_scan(kb_scan),
    .kb_keys(kb_keys),

    .tape_in(status[11] ? line[2] : tape_level),
    .tape_poll(tape_poll),
    .tape_out(tape_out),

    // a single port takes any of the joysticks
    .joy_k3(status[4]),
    .joy_k4(status[5]),
    .joy_a(both_joys ? joy_a : joy_a | joy_b),
    .joy_b(both_joys ? joy_b : joy_a | joy_b),

    .mouse_on(status[6]),
    .mouse_strobe(mouse_strobe),
    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_buttons(mouse_flags[1:0]),

    .mif85_on(status[3]),
    .beeper(beeper),
    .mif85_l(mif85_l),
    .mif85_r(mif85_r),
    .red_led(red_led),

    .color_mode(status[2:1]),
    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .r(red),
    .g(green),
    .b(blue)
);

///////////////////   VIDEO   ///////////////////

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

    .R(red),
    .G(green),
    .B(blue),
    .HBlank(hblank),
    .VBlank(vblank),
    .HSync(hsync),
    .VSync(vsync),

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    .ce_divider(3'd2),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[8:7]),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
wire tape_sound = status[13] & (tape_out ^ (tape_playing & tape_level));
wire [15:0] base = {2'b00, beeper, 13'd0} + {3'b000, tape_sound, 12'd0};
wire [15:0] audio_l = base + (status[3] ? {2'b00, mif85_l, 6'd0} : 16'd0);
wire [15:0] audio_r = base + (status[3] ? {2'b00, mif85_r, 6'd0} : 16'd0);

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd36_857_143),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_l),
    .right_chan(audio_r)
);
`endif

endmodule
