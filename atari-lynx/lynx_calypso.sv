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

module lynx_calypso(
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

`include "build_id.v"
parameter CONF_STR = {
    "AtariLynx;;",
    "F0,ROM,Load BIOS;",
    "F1,LNXLYXO  ,Load Cartridge;",
    `SEP
    "O12,Orientation,Horizontal,Vertical,Vertical 180;",
    "O3,FPS Overlay,Off,On;",
    "O4,Pause when OSD is open,Off,On;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

localparam CLK_HZ = 64_000_000;

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire clk_sdram;
wire clk_vid;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .c2(clk_vid),
    .locked(pll_locked)
);

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joy0;
wire [31:0] joy1;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [15:0] ioctl_dout;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(0),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk_sys),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_CLK(SPI_SCK),
    .SPI_MOSI(SPI_DI),
    .SPI_MISO(SPI_DO),

    .conf_str(CONF_STR),
    .status(status),
    .buttons(buttons),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .joystick_0(joy0),
    .joystick_1(joy1)
);

data_io #(
    .DOUT_16(1'b1))
data_io(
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

wire cart_download = ioctl_download && ioctl_index[5:0] == 6'd1;
wire bios_download = ioctl_download && ioctl_index[5:0] == 6'd0;

// keyboard: cursors, Z/X buttons B/A, 1/2 options, P pause
reg [8:0] kbd_joy = 9'd0;
always @(posedge clk_sys) begin
    if (key_strobe) begin
        case ({key_extended, key_code})
            9'h174: kbd_joy[0] <= key_pressed;
            9'h16b: kbd_joy[1] <= key_pressed;
            9'h172: kbd_joy[2] <= key_pressed;
            9'h175: kbd_joy[3] <= key_pressed;
            9'h022: kbd_joy[4] <= key_pressed;
            9'h01a: kbd_joy[5] <= key_pressed;
            9'h016: kbd_joy[6] <= key_pressed;
            9'h01e: kbd_joy[7] <= key_pressed;
            9'h04d: kbd_joy[8] <= key_pressed;
            default: ;
        endcase
    end
end

wire [8:0] joy = joy0[8:0] | joy1[8:0] | kbd_joy;

// the Lynx's own directions when it is held upright
wire [1:0] orientation = status[2:1];
reg joy_up;
reg joy_down;
reg joy_left;
reg joy_right;
always @(posedge clk_sys) begin
    case (orientation)
        2'd1: {joy_up, joy_down, joy_left, joy_right} <= {joy[0], joy[1], joy[3], joy[2]};
        2'd2: {joy_up, joy_down, joy_left, joy_right} <= {joy[1], joy[0], joy[2], joy[3]};
        default: {joy_up, joy_down, joy_left, joy_right} <= {joy[3], joy[2], joy[1], joy[0]};
    endcase
end

/////////////////  RESET  /////////////////////////

wire sdram_ready;
reg reset = 1'b1;
always @(posedge clk_sys) begin
    reset <= status[0] | buttons[1] | ioctl_download | ~sdram_ready;
end

///////////////////   CORE   ///////////////////

// size of the cartridge, for images without a header
reg [19:0] cart_size = 20'd0;
always @(posedge clk_sys) begin
    if (cart_download & ioctl_wr) begin
        cart_size <= ioctl_addr[19:0];
    end
end

// the BIOS RAM is 8 bits wide
reg [8:0] bios_addr;
reg [7:0] bios_data;
reg [7:0] bios_data_hi;
reg bios_wr = 1'b0;
reg bios_wr_hi = 1'b0;
always @(posedge clk_sys) begin
    bios_wr <= 1'b0;
    bios_wr_hi <= 1'b0;
    if (bios_download & ioctl_wr & ioctl_addr[24:9] == 16'd0) begin
        bios_addr <= ioctl_addr[8:0];
        bios_data <= ioctl_dout[7:0];
        bios_data_hi <= ioctl_dout[15:8];
        bios_wr <= 1'b1;
        bios_wr_hi <= 1'b1;
    end else if (bios_wr_hi) begin
        bios_addr <= bios_addr + 9'd1;
        bios_data <= bios_data_hi;
        bios_wr <= 1'b1;
    end
end

wire osd_enable;
reg [1:0] osd_s;
reg pause;
always @(posedge clk_sys) begin
    osd_s <= {osd_s[0], osd_enable};
    pause <= status[4] & osd_s[1];
end

wire [19:0] rom_addr;
wire [15:0] rom_data;
wire rom_req;
wire rom_ack;

wire ram_slot;
wire ram_en;
wire [15:0] ram_addr;
wire [7:0] ram_din;
wire ram_we;
wire [7:0] ram_dout;
wire ram_stall;
wire [15:0] ramb_addr;
wire [7:0] ramb_din;
wire ramb_we;

wire [13:0] pixel_addr;
wire [11:0] pixel_data;
wire pixel_we;

wire [15:0] audio_l;
wire [15:0] audio_r;

LynxTop LynxTop(
    .clk(clk_sys),
    .reset_in(reset),
    .pause_in(pause),

    .rom_addr(rom_addr),
    .rom_byte(rom_addr[0] ? rom_data[15:8] : rom_data[7:0]),
    .rom_req(rom_req),
    .rom_ack(rom_ack),

    .romsize(cart_size),
    .romwrite_data(ioctl_dout),
    .romwrite_addr(ioctl_addr[19:0]),
    .romwrite_wren(cart_download & ioctl_wr),

    .bios_wraddr(bios_addr),
    .bios_wrdata(bios_data),
    .bios_wr(bios_wr),

    .pixel_out_addr(pixel_addr),
    .pixel_out_data(pixel_data),
    .pixel_out_we(pixel_we),

    .audio_l(audio_l),
    .audio_r(audio_r),

    .ram_slot(ram_slot),
    .ram_en(ram_en),
    .ram_addr(ram_addr),
    .ram_dataWrite(ram_din),
    .ram_wren(ram_we),
    .ram_dataIn(ram_dout),
    .ram_stall(ram_stall),
    .ramb_addr(ramb_addr),
    .ramb_dataOut(ramb_din),
    .ramb_wren(ramb_we),

    .fastforward(1'b0),
    .turbo(1'b0),
    .speedselect(2'b00),
    .fpsoverlay_on(status[3]),

    .JoyUP(joy_up),
    .JoyDown(joy_down),
    .JoyLeft(joy_left),
    .JoyRight(joy_right),
    .KeyA(joy[4]),
    .KeyB(joy[5]),
    .Option1(joy[6]),
    .Option2(joy[7]),
    .KeyPause(joy[8]),

    // no savestates, rewind or cheats
    .increaseSSHeaderCount(1'b0),
    .save_state(1'b0),
    .load_state(1'b0),
    .savestate_number(2'd0),
    .state_loaded(),
    .SAVE_out_Din(),
    .SAVE_out_Dout(64'd0),
    .SAVE_out_Adr(),
    .SAVE_out_rnw(),
    .SAVE_out_ena(),
    .SAVE_out_be(),
    .SAVE_out_done(1'b0),
    .rewind_on(1'b0),
    .rewind_active(1'b0),
    .cheat_clear(1'b0),
    .cheats_enabled(1'b0),
    .cheat_on(1'b0),
    .cheat_in(128'd0),
    .cheats_active()
);

/////////////////  MEMORY  ////////////////////////

wire [11:0] sdram_a;

assign SDRAM_A = {1'b0, sdram_a};
assign SDRAM_CLK = clk_sdram;

lynx_sdram #(
    .CLK_HZ(CLK_HZ))
lynx_sdram(
    .clk(clk_sys),
    .init(~pll_locked),
    .ready(sdram_ready),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(sdram_a),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_CKE(SDRAM_CKE),

    .slot(ram_slot),
    .ram_en(ram_en),
    .ram_addr(ram_addr),
    .ram_we(ram_we),
    .ram_din(ram_din),
    .ram_dout(ram_dout),
    .ram_stall(ram_stall),

    .ramb_we(ramb_we),
    .ramb_addr(ramb_addr),
    .ramb_din(ramb_din),

    .cart_we(cart_download & ioctl_wr),
    .cart_waddr(ioctl_addr[19:1]),
    .cart_din(ioctl_dout),

    .cart_rd(rom_req),
    .cart_raddr(rom_addr[19:1]),
    .cart_dout(rom_data),
    .cart_ack(rom_ack)
);

///////////////////   VIDEO   ///////////////////

wire [3:0] R;
wire [3:0] G;
wire [3:0] B;
wire hsync_n;
wire vsync_n;
wire hblank;
wire vblank;

lynx_video lynx_video(
    .clk_sys(clk_sys),
    .clk_vid(clk_vid),

    .pixel_we(pixel_we),
    .pixel_addr(pixel_addr),
    .pixel_data(pixel_data),

    .orientation(orientation),

    .r(R),
    .g(G),
    .b(B),
    .hsync_n(hsync_n),
    .vsync_n(vsync_n),
    .hblank(hblank),
    .vblank(vblank)
);

mist_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(11),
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
    .HSync(hsync_n),
    .VSync(vsync_n),
    .osd_enable(osd_enable),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(1'b1),
    .scanlines(2'b00),
    .ypbpr(1'b0)
);

///////////////////   AUDIO   ///////////////////

`ifdef I2S_AUDIO
i2s i2s(
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(CLK_HZ),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_l),
    .right_chan(audio_r)
);
`endif

endmodule
