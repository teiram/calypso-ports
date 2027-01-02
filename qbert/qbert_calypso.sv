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

module qbert_calypso(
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

    output [11:0] SDRAM_A,         // the board's SDRAM has A0-A11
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
wire TAPE_SOUND=UART_RX;
`endif

// LEDs (lit = 1): 0 ROM download, 1 program ROM check failed (PSRAM)
assign LED[0] = ioctl_download;
assign LED[1] = prgrom_chk_bad;
assign LED[7:2] = 6'd0;

`include "build_id.v"
localparam CONF_STR = {
  "QBert;;",
  `SEP
  "F0,ROM,Rom reload;",
  "O45,Scanlines,Off,25%,50%,75%;",
  "O3,Blend,Off,On;",
  "OCD,Screen rotation,Off,Left,Right;",
  "OE,Rotation filter,Off,On;",
  "O89,OSD rotation,Off,Left,Right;",
  "OB,VFlip,Off,On;",
  `SEP
  "O6,Test mode,Off,On;",
  "O7,Original column bug,Off,On;",
  "OA,Diagonal joystick,Off,On;",
  `SEP
  "T0,Reset;",
  "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

/////////////////  CLOCKS  ////////////////////////
wire clk_sys, clk_80, clk_10, core_clk /* synthesis keep */;
wire clk_sdram;     // clk_80 2.5 ns early, for the SDRAM read capture
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_80),
    .c2(clk_10),
    .c3(core_clk),
    .c4(clk_sdram),
    .locked(pll_locked)
);

reg [3:0] cnt1;
reg cpu_clk; // clock enable
always @(posedge clk_sys) begin
    cnt1 <= cnt1 + 4'd1;
    if (cnt1 == 4'd9) begin
        cnt1 <= 4'd0;
        cpu_clk <= 1'b1;
    end
    else cpu_clk <= 1'b0;
end

// derive sound clock from clk_sys
reg [5:0] cnt2;
reg sound_clk;
always @(posedge clk_sys) begin
    cnt2 <= cnt2 + 6'd1;
    sound_clk <= 1'b0;
    if (cnt2 == 6'd55) begin
        cnt2 <= 6'd0;
        sound_clk <= 1'b1;
    end
end


reg clk_5;
always @(posedge clk_10) clk_5 <= ~clk_5;


/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joystick_0, joystick_1;
wire [8:0] spinner_0;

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

    .joystick_0(joystick_0),
    .joystick_1(joystick_1)
);

data_io data_io(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
    .clkref_n(1'b0),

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

// RAMS
wire fgrom_download /* synthesis keep */ = ioctl_download && ioctl_addr >= 17'h0c000 && ioctl_addr < 17'h1c000 && ioctl_index == 8'd0;
wire prgrom_download = ioctl_download && ioctl_addr >= 17'h02000 && ioctl_addr < 17'h0c000 && ioctl_index == 8'd0;
wire [1:0] byte_addr /* synthesis keep */;
wire [16:0] fgrom_write_addr /* synthesis keep */= ioctl_addr[16:0] - 17'h0c000;
 
always @(*) begin
    case (ioctl_addr[16:14]) 
        3'b011: byte_addr = 2'b00;
        3'b100: byte_addr = 2'b01;
        3'b101: byte_addr = 2'b10;
        3'b110: byte_addr = 2'b11;
        default: byte_addr = 2'b00;
    endcase
end

// sprite ROM download: one toggle per byte
reg fgrom_req = 1'b0;
reg [14:0] fgrom_wr_addr;
reg [1:0] fgrom_wr_ds;
reg [7:0] fgrom_wr_data;
always @(posedge clk_sys) begin
    if (fgrom_download & ioctl_wr) begin
        fgrom_req <= ~fgrom_req;
        fgrom_wr_addr <= {fgrom_write_addr[13:0], byte_addr[1]};
        fgrom_wr_ds <= {byte_addr[0], ~byte_addr[0]};
        fgrom_wr_data <= ioctl_dout;
    end
end

wire fgrom_load;
wire [12:0] fgrom_addr;
wire [63:0] fgrom_dout;

// rotated picture
wire vidin_req;
wire [1:0] vidin_frame;
wire [10:0] vidin_row;
wire [10:0] vidin_col;
wire [15:0] vidin_d;
wire vidin_ack;
wire vidout_req;
wire [1:0] vidout_frame;
wire [10:0] vidout_row;
wire [10:0] vidout_col;
wire [15:0] vidout_d;
wire vidout_ack;

assign SDRAM_CLK = clk_sdram;
assign SDRAM_CKE = 1;

sdram_rotate sdram_rotate(
    .clk(clk_80),
    .init(~pll_locked),

    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCAS(SDRAM_nCAS),

    .dl_req(fgrom_req),
    .dl_addr(fgrom_wr_addr),
    .dl_ds(fgrom_wr_ds),
    .dl_data(fgrom_wr_data),


    .rom_load(fgrom_load),
    .rom_addr(fgrom_addr),
    .rom_dout(fgrom_dout),

    .vidin_req(vidin_req),
    .vidin_frame(vidin_frame[0]),
    .vidin_row(vidin_row[9:0]),
    .vidin_col(vidin_col[9:0]),
    .vidin_d(vidin_d),
    .vidin_ack(vidin_ack),

    .vidout_req(vidout_req),
    .vidout_frame(vidout_frame[0]),
    .vidout_row(vidout_row[9:0]),
    .vidout_col(vidout_col[9:0]),
    .vidout_d(vidout_d),
    .vidout_ack(vidout_ack)
);


// program ROM in the PSRAM (qbert_prgrom.sv, common/psram)
wire [15:0] prgrom_addr;
wire prgrom_rd;
wire [7:0] prgrom_dout;
wire prgrom_ready;
wire prgrom_chk_done;
wire prgrom_chk_bad;
qbert_prgrom prgrom(
    .clk(core_clk),
    .init(~pll_locked),

    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),

    .dl(prgrom_download),
    .dl_wr(ioctl_wr),
    .dl_addr(ioctl_addr[15:0] - 16'h2000),
    .dl_data(ioctl_dout),

    .rd_addr(prgrom_addr),
    .dout(prgrom_dout),
    .ready(prgrom_ready),

    .chk_done(prgrom_chk_done),
    .chk_bad(prgrom_chk_bad)
);

wire hblank, vblank;
wire hsync, vsync;

// TODO: Check this
// read dip switches

reg [7:0] sw[8];
always @(posedge clk_sys) if (ioctl_wr && (ioctl_index==254) && !ioctl_addr[24:3]) sw[ioctl_addr[2:0]] <= ioctl_dout;

wire HBlank, VBlank;
wire HSync, VSync;

wire [5:0] OP2720;

localparam mod_qbert = 0;
localparam mod_qub = 1;
localparam mod_mplanets = 2;
localparam mod_krull = 3;
localparam mod_curvebal = 4;
localparam mod_tylz = 5;
localparam mod_insector = 6;

reg [7:0] mod = 8'd0;
always @(posedge clk_sys) if (ioctl_wr & (ioctl_index==1)) mod <= ioctl_dout;

wire [7:0] IP1710;
wire [7:0] IP4740;
wire [7:0] IPA1J2;

always @(*) begin
    IPA1J2 <= 8'd0;

    IP1710 <= {
        joystick_0[4],  // test 1
        ~status[6],     // test 2
        2'b0,
        joystick_0[7],  // coin 1
        1'b0,           //joystick_0[6], // coin 2
        joystick_0[6], // p2
        joystick_0[5]  // p1
    };

    if (~status[10]) begin
        IP4740 <= {
            4'b0,
            joystick_0[2], // left
            joystick_0[3], // right
            joystick_0[1], // up
            joystick_0[0]  // down
        };
    end

    case (mod)
    mod_qbert:
    begin
        if (status[10]) begin
            IP4740 <= {
                4'b0,
                joystick_0[2] & joystick_0[1], // left + up
                joystick_0[3] & joystick_0[0], // right + down
                joystick_0[1] & joystick_0[3], // up + right
                joystick_0[0] & joystick_0[2] // down + left
            };
        end
    end

    mod_qub:
    begin
    end

    mod_mplanets:
    begin
        IP1710 <= {
            ~status[6],    // test 2
            joystick_0[9], // test 1
            2'b0,
            1'b0,
            1'b0, // coin 1
            1'b0, // coin 2
            joystick_0[7]  // coin
        };

        IP4740 <= {
            joystick_0[8],// button 2

            joystick_0[6], // p2
            joystick_0[5],  // p1

            joystick_0[4], // button 1
            joystick_0[1], // up
            joystick_0[2], // right
            joystick_0[0],  // down
            joystick_0[3] // left
        };
      
        IPA1J2 <= spinner_0[7:0];
      
    end

    mod_krull:
    begin
    end

    mod_curvebal:
    begin
        IP1710 <= {
            2'b0,
            1'b0, // p2
            1'b0,//joystick_0[6],
            1'b0,// coin 2
            joystick_0[7], // coin 1
            joystick_0[8], // test 1
            ~status[6],    // test 2
        };

        IP4740 <= {
            1'b0, // n/a
            joystick_0[9], // bunt
            1'b0, // n/a
            joystick_0[11], // pitch right
            1'b0, // n/a
            joystick_0[10], // pitch left
            joystick_0[4], // swing
            1'b0
        };
    end

    mod_tylz:
    begin
        IP1710 <= { // IN1
            4'b0,
            joystick_0[7], // coin 1
            1'b0,//joystick_0[6], // coin 2
            joystick_0[4], // test 1
            ~status[6]
        };

        IP4740 <= { // IN4
            1'b0,
            joystick_0[6], // p2
            joystick_0[5],  // p1

            joystick_0[8], // button 1
            joystick_0[3], // right
            joystick_0[0], // down
            joystick_0[2], // left
            joystick_0[1]  // up
        };
    end
    mod_insector:
    begin
        IP1710 <= { // IN1
            1'b0,
            ~status[6],
            joystick_1[9],
            joystick_1[8],
            1'b0,//joystick_0[6], // coin 2
            joystick_0[7], // coin 1
            joystick_0[9],
            joystick_0[8]
        };

        IP4740 <= { // IN4
            joystick_1[1],
            joystick_1[2],
            joystick_1[0],
            joystick_1[3],


            joystick_0[1],
            joystick_0[2],
            joystick_0[0],
            joystick_0[3]
        };
    end
    default:
    begin
    end
    endcase
end

wire [15:0] audio_votrax;
wire [15:0] audio_dac;
wire [7:0] red, green, blue;

wire rom_init = ioctl_download && (ioctl_index==0);   // also holds the CPU in reset
wire reset = status[0] | buttons[1] | ~pll_locked | rom_init | ~prgrom_chk_done;

mylstar_board mylstar_board
(
  .clk_sys(clk_sys),
  .reset(reset),

  .CLK(clk_10),
  .CLK5(clk_5),

  .CPU_CORE_CLK(clk_sys),           // 50 MHz: the 8088 core does not reach 100 MHz here
  .CPU_CLK(cpu_clk),

  .red(red),
  .green(green),
  .blue(blue),

  .IP1710(IP1710),
  .IP4740(IP4740),
  .IPA1J2(IPA1J2),
  .OP2720(OP2720),
  .OP3337(),

  .dip_switch(sw[0]),

  .rom_init(rom_init),
  .rom_init_address(ioctl_addr),
  .rom_init_data(ioctl_dout),
  .rom_index(ioctl_index),
  
  .vflip(status[11]),
  .hflip(1'b0),

  .prgrom_addr(prgrom_addr),
  .prgrom_rd(prgrom_rd),
  .prgrom_dout(prgrom_dout),
  .prgrom_ready(prgrom_ready),
  
  .fgrom_addr(fgrom_addr),
  .fgrom_load(fgrom_load),
  .fgrom_dout(fgrom_dout)
);


// audio board
ma216_board ma216_board(
  .clk(sound_clk),
  .clk_sys(clk_sys),
  .reset(reset),
  .IP2720(OP2720),
  .audio_votrax(audio_votrax),
  .audio_dac(audio_dac),
  .rom_init(rom_init),
  .rom_init_address(ioctl_addr),
  .rom_init_data(ioctl_dout)
);

// 256x240 15KHz 60Hz


// OSD settings into the video clock domain
reg [1:0] scanlines;
reg blend;
reg [1:0] osd_rotate;
reg [1:0] screen_rotate;    // 1 - clockwise, 2 - counterclockwise
reg rotate_filter;
reg sd_disable;
always @(posedge clk_80) begin
    scanlines <= status[5:4];
    blend <= status[3];
    screen_rotate <= {status[13:12] == 2'd1, status[13:12] == 2'd2};
    rotate_filter <= status[14];
    // the OSD is already upright on a rotated picture; at 15 kHz there is no rotation
    osd_rotate <= |screen_rotate && !sd_disable ? 2'b00 : {status[9], |status[9:8]};    // [0] rotate, [1] direction
    sd_disable <= scandoubler_disable;
end


wire [23:0] rgbout;
HVGEN hvgen(
  .vclk(clk_5),
  .rgbin({red, green, blue}),
  .rgbout(rgbout),
  .hb(hblank),
  .vb(vblank),
  .hs(hsync),
  .vs(vsync),
  .colfix(~status[7])
);


`ifdef I2S_AUDIO
i2s i2s (
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd50_000_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan(audio_votrax),
    .right_chan(audio_dac)
);
`endif

// The picture into clk_80. HSync goes 4 clocks late, so the scandoubler, which
// counts from it, takes the pixels away from their edges
reg [11:0] rgb_q;
reg hblank_q;
reg vblank_q;
reg vsync_q;
reg [4:0] hsync_q;
always @(posedge clk_80) begin
    rgb_q <= {rgbout[23:20], rgbout[15:12], rgbout[7:4]};
    hblank_q <= hblank;
    vblank_q <= vblank;
    vsync_q <= vsync;
    hsync_q <= {hsync_q[3:0], hsync};
end

mist_rotate_video #(
    .COLOR_DEPTH(4),
    .SD_HCNT_WIDTH(9),
    .USE_BLANKS(1'b1),
    .OSD_COLOR(3'b001),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .BIG_OSD(BIG_OSD))
mist_rotate_video(
    .clk_sys(clk_80),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),

    .R(rgb_q[11:8]),
    .G(rgb_q[7:4]),
    .B(rgb_q[3:0]),
    .HBlank(hblank_q),
    .VBlank(vblank_q),
    .HSync(hsync_q[4]),
    .VSync(vsync_q),

    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    .ce_divider(4'd15),
    .scandoubler_disable(sd_disable),
    .rotateonly(1'b0),
    .no_csync(no_csync),
    .scanlines(scanlines),
    .blend(blend),
    .rotate(osd_rotate),
    .rotate_screen(screen_rotate),
    .rotate_hfilter(rotate_filter),
    .rotate_vfilter(1'b1),          // rows of 1 and 2 lines show in the movement without it
    .ypbpr(ypbpr),

    .vidin_req(vidin_req),
    .vidin_frame(vidin_frame),
    .vidin_row(vidin_row),
    .vidin_col(vidin_col),
    .vidin_d(vidin_d),
    .vidin_ack(vidin_ack),

    .vidout_req(vidout_req),
    .vidout_frame(vidout_frame),
    .vidout_row(vidout_row),
    .vidout_col(vidout_col),
    .vidout_d(vidout_d),
    .vidout_ack(vidout_ack)
);
endmodule

module HVGEN (
  input vclk,
  input [23:0] rgbin,
  output [23:0] rgbout,
  input colfix,
  output reg hb = 1,
  output reg vb = 1,
  output reg hs = 1,
  output reg vs = 1
);

wire [7:0] endhb = colfix ? 5 : 0;
reg [8:0] hcnt;
reg [7:0] vcnt;
assign rgbout = hb | vb ? 24'd0 : rgbin;
always @(posedge vclk) begin
  hcnt <= hcnt + 1'b1;
  case (hcnt)
    0: hb <= colfix ? 1'b1 : 1'b0; // keep hbl active if colfix
    5: hb <= 1'b0;
    255: hb <= 1'b1;
    283: hs <= 1'b0;
    303: hs <= 1'b1;
    317: begin
      vcnt <= vcnt + 1'b1;
      hcnt <= 1'b0;
      case (vcnt)
        239: vb <= 1'b1;
        // early and short: VGA monitors want about 33 (doubled) lines from VSync to the picture
        240: vs <= 1'b0;
        241: vs <= 1'b1;
        255: begin vcnt <= 1'b0; vb <= 1'b0; end
      endcase
    end
  endcase
end

endmodule