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

module sharpmz80b_calypso(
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
assign LED[1] = motor;
assign LED[2] = floppy_motor;
assign LED[7:3] = 5'd0;

`include "build_id.v"
localparam CONF_STR = {
    "MZ80B;;",
    `SEP
    "O7,Model,MZ-80B,MZ-2000;",
    `SEP
    "S0U,DSKD88D77,Drive 1;",
    "S1U,DSKD88D77,Drive 2;",
    "OA,Floppy Speed,Original,Fast;",
    `SEP
    "F1,MZFM12MZT,Load Tape;",
    "T1,Rewind Tape;",
    "O23,Tape Input,File,Line,Line Inverted;",
    "O4,Tape Audio,Off,On;",
    `SEP
    "O56,Scanlines,Off,25%,50%,75%;",
    "O89,Screen,Default,Green,White,Amber;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk_sys; // 32 MHz, 8 times the CPU and twice the dot clock
wire clk_sdram; // 64 MHz
wire clk_sdram_pin; // the same, 2 ns earlier
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .c2(clk_sdram_pin),
    .locked(pll_locked)
);

wire clk_pixel; // 25 MHz

pll_video pll_video(
    .inclk0(CLK12M),
    .c0(clk_pixel),
    .locked()
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;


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
    .img_size(img_size),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended)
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

wire mz2000 = status[7];
reg old_model;

always @(posedge clk_sys)
    old_model <= mz2000;

wire reset = status[0] | buttons[1] | ~pll_locked | mz2000 != old_model;

/////////////////  MEMORY  ////////////////////////

wire mem_rd;
wire mem_wr;
wire [22:0] mem_addr;
wire [7:0] mem_din;
wire [7:0] mem_dout;
wire graph_rd;
wire [22:4] graph_addr;
wire [127:0] graph_group;
wire tape_rd;
wire [22:0] tape_addr;
wire [7:0] tape_dout;
wire tape_valid;
wire tape_wr;
wire [22:0] tape_waddr;
wire [7:0] tape_din;
wire [15:0] sdram_dq_o;
wire sdram_dq_oe;

assign SDRAM_CLK = clk_sdram_pin;
assign SDRAM_CKE = 1'b1;
assign SDRAM_DQ = sdram_dq_oe ? sdram_dq_o : 16'hzzzz;
assign {SDRAM_DQMH, SDRAM_DQML} = SDRAM_A[12:11];

memory memory(
    .clk(clk_sdram),
    .clk_sys(clk_sys),
    .reset(~pll_locked),

    .cpu_rd(mem_rd),
    .cpu_wr(mem_wr),
    .cpu_addr(mem_addr),
    .cpu_din(mem_din),
    .cpu_dout(mem_dout),

    .graph_rd(graph_rd),
    .graph_addr(graph_addr),
    .graph_dout(graph_group),

    .tape_rd(tape_rd),
    .tape_addr(tape_addr),
    .tape_dout(tape_dout),
    .tape_valid(tape_valid),

    .load_wr(tape_wr),
    .load_addr(tape_waddr),
    .load_din(tape_din),

    .sdram_a(SDRAM_A),
    .sdram_ba(SDRAM_BA),
    .sdram_ncs(SDRAM_nCS),
    .sdram_nras(SDRAM_nRAS),
    .sdram_ncas(SDRAM_nCAS),
    .sdram_nwe(SDRAM_nWE),
    .sdram_dq_o(sdram_dq_o),
    .sdram_dq_oe(sdram_dq_oe),
    .sdram_dq_i(SDRAM_DQ)
);

/////////////////  TAPE  //////////////////////////

wire tape_load = ioctl_download & ioctl_index[5:0] == 6'd1;
wire tape_loaded;
wire tape_ended;
wire tape_rewind;
wire tape_playing;
wire tape_data;
wire tape_out;
wire motor;
wire tape_line = status[3:2] != 2'd0;
reg [2:0] line;

always @(posedge clk_sys)
    line <= {line[1:0], TAPE_SOUND ^ status[3]};

tape tape(
    .clk(clk_sys),
    .reset(reset),

    .download(tape_load),
    .wr(ioctl_wr),
    .din(ioctl_dout),

    .rewind(status[1] | tape_rewind),
    .motor(motor),

    .load_wr(tape_wr),
    .load_addr(tape_waddr),
    .load_din(tape_din),

    .mem_rd(tape_rd),
    .mem_addr(tape_addr),
    .mem_dout(tape_dout),
    .mem_valid(tape_valid),

    .loaded(tape_loaded),
    .ended(tape_ended),
    .playing(tape_playing),
    .data(tape_data)
);

///////////////////   CORE   ///////////////////

wire [4:0] kb_row;
wire [7:0] kb_keys;
wire kb_break_n;

keyboard keyboard(
    .clk(clk_sys),
    .reset(~pll_locked),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .row(kb_row),
    .keys(kb_keys),
    .break_n(kb_break_n)
);

wire fd_cs;
wire fd_rd;
wire fd_wr;
wire [2:0] fd_addr;
wire [7:0] fd_din;
wire [7:0] fd_dout;
wire fd_reset;

wire floppy_motor;

floppy #(
    .CLK_HZ(32_000_000))
floppy(
    .clk(clk_sys),
    .reset(fd_reset),
    .fast(status[10]),

    .sel(fd_cs),
    .rd(fd_rd),
    .wr(fd_wr),
    .addr(fd_addr),
    .din(fd_din),
    .dout(fd_dout),
    .int_n(),
    .motor(floppy_motor),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr)
);

wire sound;
wire core_hblank;
wire core_vblank;
wire ce_dot;
wire pixel;
wire [2:0] dot_color; // green, red, blue

machine machine(
    .clk(clk_sys),
    .reset(reset),
    .mz2000(mz2000),
    .pause(tape_load),

    .mem_rd(mem_rd),
    .mem_wr(mem_wr),
    .mem_addr(mem_addr),
    .mem_din(mem_din),
    .mem_dout(mem_dout),
    .graph_rd(graph_rd),
    .graph_addr(graph_addr),
    .graph_group(graph_group),

    .kb_row(kb_row),
    .kb_keys(kb_keys),
    .kb_break_n(kb_break_n),

    .tape_loaded(tape_loaded | tape_line),
    .tape_ended(tape_ended & ~tape_line),
    .tape_in(tape_line ? line[2] : tape_data),
    .motor(motor),
    .rewind(tape_rewind),
    .tape_out(tape_out),

    .fd_cs(fd_cs),
    .fd_rd(fd_rd),
    .fd_wr(fd_wr),
    .fd_addr(fd_addr),
    .fd_din(fd_din),
    .fd_dout(fd_dout),
    .fd_reset(fd_reset),

    .sound(sound),

    .hs(),
    .vs(),
    .hb(core_hblank),
    .vb(core_vblank),
    .pixel(pixel),
    .color(dot_color),
    .ce_dot(ce_dot)
);

///////////////////   VIDEO   ///////////////////

reg [23:0] color;

always @(*) begin
    case (status[9:8])
        2'd2: color = 24'hffffff;
        2'd3: color = 24'hffb000;
        default: color = 24'h33ff66;
    endcase
end

// by default the MZ-2000 is in its color monitor, and the others are the one it has inside
wire color_monitor = mz2000 & status[9:8] == 2'd0;

// the monitor has its own clock, see vga_lines.sv
wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [3:0] red;
wire [3:0] green;
wire [3:0] blue;

vga_lines vga_lines(
    .clk(clk_sys),
    .ce(ce_dot),
    .hblank(core_hblank),
    .vblank(core_vblank),
    .color(color_monitor ? dot_color : {2'b00, pixel}),

    .clk_pixel(clk_pixel),
    .tv(scandoubler_disable),
    .mono(color_monitor ? 24'd0 : color),
    .scanlines(status[6:5]),

    .hs(hsync),
    .vs(vsync),
    .hb(hblank),
    .vb(vblank),
    .r(red),
    .g(green),
    .b(blue)
);

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(10),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk_pixel),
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

    // the lines come already doubled
    .ce_divider(3'd1),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync | ~scandoubler_disable),
    .scanlines(2'd0),
    .ypbpr(ypbpr)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
wire tape_sound = status[4] & motor & (tape_out ^ (tape_playing & tape_data));
wire [15:0] audio = {2'b00, sound, 13'd0} + {3'b000, tape_sound, 12'd0};

i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd32_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio),
    .right_chan(audio)
);
`endif

endmodule
