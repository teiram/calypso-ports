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

module votrax_calypso(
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

wire text_playing;
assign LED[0] = ~ioctl_download;
assign LED[1] = ~text_playing;

assign {SDRAM_A, SDRAM_DQML, SDRAM_DQMH, SDRAM_BA, SDRAM_CLK, SDRAM_CKE} = 'd0;
assign {SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 4'b1111;
assign SDRAM_DQ = 13'bzzzzzzzzzzzzz;


`include "build_id.v"
parameter CONF_STR = {
    "VOTRAX;;",
    "F1,TXT,Load text;",
    `SEP
    "T1,Speak;",
    "T2,Stop;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////

wire clk36m;
wire clk_cpu;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk36m),
    .c1(clk_cpu),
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

wire [7:0] serial_data;
wire serial_strobe;

user_io #(
    .SERIAL_CHANNEL(3'd2),
    .STRLEN($size(CONF_STR)>>3),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk36m),

    .SPI_SS_IO(CONF_DATA0),
    .SPI_CLK(SPI_SCK),
    .SPI_MOSI(SPI_DI),
    .SPI_MISO(SPI_DO),

    .conf_str(CONF_STR),
    .status(status),
    .scandoubler_disable(),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .buttons(buttons),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    
    .serial_data(serial_data),
    .serial_strobe(serial_strobe)
);


data_io data_io(
    .clk_sys(clk36m),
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

/////////////////  RESET  /////////////////////////
wire reset = status[0] | buttons[1] | ~pll_locked;

wire [15:0] address;
wire [7:0] data_out;
reg [7:0] data_in;
wire rw;
wire vma;


wire sc01_ar;
wire [17:0] sc01_audio;
wire sc01_audio_valid;
reg sc01_stb = 1'b0;

wire [7:0] ram_q;

ram ram(
    .clock(clk36m),
    .address(address[9:0]),
    .data(data_out),
    .wren(ram_we),
    .q(ram_q)
);

wire [7:0] rom_q;
rom rom(
    .clock(clk36m),
    .address(address[11:0]),
    .q(rom_q)
);

wire ram_we = (address[14:13] == 2'b00) && !rw;

// The text is loaded with the OSD and reaches the ROM through the serial port
wire acia_sel = vma && (address[14:13] == 2'b01) && address[1];
wire [7:0] acia_q;
serial_text serial_text(
    .clk(clk36m),
    .reset(reset),

    .load(ioctl_download),
    .load_wr(ioctl_wr),
    .load_addr(ioctl_addr),
    .load_data(ioctl_dout),

    .start(status[1]),
    .stop(status[2]),
    .playing(text_playing),

    .rd(acia_sel & rw),
    .wr(acia_sel & ~rw),
    .rs(address[0]),
    .din(data_out),
    .dout(acia_q),

    .tx_data(serial_data),
    .tx_strobe(serial_strobe)
);

// 0000H RAM 1K, 2000H ACIA, 4000H SC-01A, 6000H ROM 4K
always @(posedge clk36m)
begin
    sc01_stb <= !reset && !rw && (address[14:13] == 2'b10);
    case (address[14:13])
        2'b00: data_in <= ram_q;
        2'b01: data_in <= acia_q;
        2'b10: data_in <= 8'd0;
        2'b11: data_in <= rom_q;
    endcase
end

cpu68 cpu(
    .clk(clk_cpu),
    .rst(reset),
    .rw(rw),
    .vma(vma),
    .address(address),
    .data_in(data_in),
    .data_out(data_out),
    .hold(1'b0),
    .halt(1'b0),
    .irq(sc01_ar),
    .nmi(1'b0)
);

sc01a sc01a(
    .clk(clk36m),
    .reset_n(~reset),

    .p(data_out[5:0]),
    .inflection(2'b00),
    .stb(sc01_stb),

    .ar(sc01_ar),

    .sclock_en(sclock_en),
    .cclock_en(cclock_en),

    .audio_out(sc01_audio),
    .audio_valid(sc01_audio_valid)
);


localparam int SC01_HZ = 64'd756_000;
localparam CLK_HZ = 64'd36_000_000;
localparam RESAMP_FREQ = 32'd48000;
parameter int INC_SC01 = (SC01_HZ * (64'd2 ** 32)) / (CLK_HZ * 18);
parameter int PHASE_INC_RESAMPL = (32'd32768 * RESAMP_FREQ * 18) / SC01_HZ;

reg sclock_en = 1'b0;
reg cclock_en = 1'b0;
reg [31:0] phase_sc01 = 'd0;


always_ff @(posedge clk36m) begin
    logic [32:0] sum;
    logic toggle;
    
    if (reset) begin
        phase_sc01 <= 'd0;
        sclock_en <= 1'b0;
        cclock_en <= 1'b0;
        toggle = 1'b0;
    end
    else begin
        sum = {1'b0, phase_sc01} + {1'b0, INC_SC01};
        phase_sc01 <= sum[31:0];
        sclock_en <= sum[32];
        cclock_en <= 1'b0;
        if (sum[32] == 1'b1) begin
            toggle = ~toggle;
            if (toggle == 1'b1) cclock_en <= 1'b1;
        end
    end
end

wire [17:0] audio;
wire audio_valid;

sc01a_resamp #(
    .CLK_HZ(CLK_HZ),
    .SAMPLE_BITS(18)
) resampler (
    .clk(clk36m),
    .reset_n(~reset),
    .s_in(sc01_audio),
    .s_valid(sc01_audio_valid),
    .phase_inc_in(PHASE_INC_RESAMPL),
    .s_out(audio),
    .s_out_valid(audio_valid)
);

reg [15:0] audio_v;

always @(posedge clk36m) begin
    if (audio_valid) audio_v <= audio[17:2];
end

i2s i2s (
    .reset(1'b0),
    .clk(clk36m),
    .clk_rate(32'd36_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),
    
    .left_chan(audio_v),
    .right_chan(audio_v)
);

wire [7:0] R = 8'd0;
wire [7:0] G = 8'd0;
wire [7:0] B = 8'd0;
wire [10:0] col;
wire [9:0] row;
wire hblank;
wire vblank;
wire hsync;
wire vsync;

vga vga(
    .clk36m(clk36m),
    .reset(reset),

    .col(col),
    .row(row),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank)
);


mist_video #(
    .COLOR_DEPTH(8),
    .SD_HCNT_WIDTH(11),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_video(
    .clk_sys(clk36m),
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
    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync),
    .scanlines(),
    .ypbpr(ypbpr)
);


endmodule
