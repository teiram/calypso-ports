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

module pacman_calypso(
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

`include "build_id.v"

localparam CONF_STR = {
    "PACMAN;;",
    "O1,Rotate Controls,Off,On;",
    "O23,Orientation,Vertical,Clockwise,Anticlockwise;",
    "O45,Scanlines,Off,25%,50%,75%;",
    "O6,Blend,Off,On;",
    "O7,Flip,Off,On;",
    "Om,Rotation filter,Off,On;",
    `SEP
    "DIP;",
    `SEP
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

wire rotate = status[1];
wire [1:0] rotate_screen = status[3:2];
wire [1:0] scanlines = status[5:4];
wire blend = status[6];
wire flip = status[7];
wire rotate_filter = status[48];

/////////////////  CLOCKS  ////////////////////////
wire clk_sys;
wire clk_vid;
wire pll_locked;
wire sdram_clk;
pll pll(
    .inclk0(CLK12M),
    .c0(clk_vid),
    .c1(sdram_clk),
    .c2(clk_sys),
    .locked(pll_locked)
);

// The clock of the memory 2 ns earlier
assign SDRAM_CLK = sdram_clk;
assign SDRAM_CKE = 1'b1;

// reset generation
reg reset = 1;
reg rom_loaded = 0;
always @(posedge clk_sys) begin
    reg ioctl_downlD;
    ioctl_downlD <= ioctl_downl;

    if (ioctl_downlD & ~ioctl_downl) rom_loaded <= 1;
    reset <= status[0] | buttons[1] | ~rom_loaded | ioctl_downl;
end

// clock enables
reg ce_6m;
always @(posedge clk_sys) begin
    reg [1:0] div;

    div <= div + 1'd1;
    ce_6m <= !div;
end

reg ce_4m;
always @(posedge clk_sys) begin
    reg [2:0] div;

    div <= div + 1'd1;
    if(div == 5) div <= 0;
    ce_4m <= !div;
end

reg ce_1m79;
always @(posedge clk_sys) begin
    reg [3:0] div;

    div <= div + 1'd1;
    if(div == 12) div <= 0;
    ce_1m79 <= !div;
end

wire ioctl_downl;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;

data_io data_io(
    .clk_sys(clk_sys),
    .SPI_SCK(SPI_SCK),
    .SPI_SS2(SPI_SS2),
    .SPI_DI(SPI_DI),
    .ioctl_download(ioctl_downl),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

assign LED[0] = ~ioctl_downl;
assign LED[7:1] = 7'd0;

wire [63:0] status;
wire [6:0] core_mod;
wire [1:0] buttons;
wire [1:0] switches;
wire [31:0] joystick_0;
wire [31:0] joystick_1;
wire scandoublerD;
wire ypbpr;
wire no_csync;
wire key_strobe;
wire key_pressed;
wire [7:0] key_code;

user_io #(
    .STRLEN(($size(CONF_STR)>>3)),
    .FEATURES(32'h0 | (BIG_OSD << 13) | (HDMI << 14)))
user_io(
    .clk_sys(clk_sys),
    .conf_str(CONF_STR),
    .SPI_CLK(SPI_SCK),
    .SPI_SS_IO(CONF_DATA0),
    .SPI_MISO(SPI_DO),
    .SPI_MOSI(SPI_DI),
    .buttons(buttons),
    .switches(switches),
    .core_mod(core_mod),
    .scandoubler_disable(scandoublerD),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_code(key_code),
    .joystick_0(joystick_0),
    .joystick_1(joystick_1),
    .status(status)
);

wire [9:0] audio;
wire hs;
wire vs;
wire hb;
wire vb;
wire [2:0] r;
wire [2:0] g;
wire [1:0] b;

reg mod_plus = 0;
reg mod_jmpst= 0;
reg mod_club = 0;
reg mod_orig = 0;
//reg mod_crush= 0;
reg mod_bird = 0;
reg mod_ms = 0;
reg mod_gork = 0;
reg mod_mrtnt= 0;
reg mod_woodp= 0;
reg mod_eeek = 0;
reg mod_alib = 0;
reg mod_ponp = 0;
reg mod_van = 0;
reg mod_pmm = 0;
reg mod_dshop= 0;
reg mod_glob = 0;
reg mod_numcr= 0;

wire mod_gm = mod_gork | mod_mrtnt;

always @(*) begin

    mod_orig = (core_mod == 0);
    mod_plus = (core_mod == 1);
    mod_club = (core_mod == 2);
    //mod_crush= (mod == 3);
    mod_bird = (core_mod == 4);
    mod_ms   = (core_mod == 5);
    mod_gork = (core_mod == 6);
    mod_mrtnt= (core_mod == 7);
    mod_woodp= (core_mod == 8);
    mod_eeek = (core_mod == 9);
    mod_alib = (core_mod == 10);
    mod_ponp = (core_mod == 11);
    mod_van  = (core_mod == 12);
    mod_pmm  = (core_mod == 13);
    mod_dshop= (core_mod == 14);
    mod_glob = (core_mod == 15);
    mod_jmpst= (core_mod == 16);
    mod_numcr= (core_mod == 17);
end

wire [7:0] in0xor = mod_ponp ? 8'hE0 : 8'hFF;
wire [7:0] in1xor = mod_ponp ? 8'h00 : 8'hFF;
wire m_cheat = m_fireC;

pacman pacman(
    .mod_plus(mod_plus),
    .mod_jmpst(mod_jmpst),
    .mod_bird(mod_bird),
    .mod_ms(mod_ms),
    .mod_mrtnt(mod_mrtnt),
    .mod_woodp(mod_woodp),
    .mod_eeek(mod_eeek),
    .mod_alib(mod_alib),
    .mod_ponp(mod_ponp | mod_van | mod_dshop),
    .mod_van(mod_van | mod_dshop),
    .mod_dshop(mod_dshop),
    .mod_glob(mod_glob),
    .mod_club(mod_club),

    .dn_addr(ioctl_addr[15:0]),
    .dn_data(ioctl_dout),
    .dn_wr(ioctl_wr && !ioctl_index),

    .in0(status[15:8] & (in0xor ^ {
        mod_eeek & m_fireB,
        (mod_alib & m_fireA) | ( mod_numcr ),
        ~mod_numcr & m_coin1,
        ((mod_orig | mod_plus | mod_ms | mod_bird | mod_alib | mod_woodp | mod_numcr) & m_cheat) | ((mod_ponp | mod_van | mod_dshop) & m_fireA),
        m_down,
        (~mod_numcr & m_right) | ( mod_numcr & m_left  ),
        (~mod_numcr & m_left ) | ( mod_numcr & m_right ),
        m_up
    })),

    .in1(status[23:16] & (in1xor ^ {
        (mod_gm & m_fireB) ,
        m_two_players | (mod_eeek & m_fireA) | (mod_jmpst & m_fireB) | (mod_numcr & m_one_player),
        (~mod_numcr&m_one_player)   | (mod_jmpst & m_fireA) | (mod_numcr & m_coin1),
        (mod_gm & m_fireA) | ((mod_alib | mod_ponp | mod_van | mod_dshop) & m_fireB),
        ~mod_pmm & m_down2,
        mod_pmm ? m_fireA : m_right2,
        ~mod_pmm & m_left2,
        (~mod_pmm & m_up2) | (mod_numcr&m_fireA)
    })),
    .dipsw1(status[31:24]),
    .dipsw2((mod_numcr| mod_ponp | mod_van | mod_dshop) ? status[39:32] : 8'hFF),

    .flip_screen(flip),

    // VGA monitors cut the top of the picture with the VSync of the original, 32 lines before it
    .h_offset(3'd0),
    .v_offset(scandoublerD ? 3'd0 : 3'd5),

    .O_VIDEO_R(r),
    .O_VIDEO_G(g),
    .O_VIDEO_B(b),
    .O_HSYNC(hs),
    .O_VSYNC(vs),
    .O_HBLANK(hb),
    .O_VBLANK(vb),
    .O_AUDIO(audio),

    .RESET(reset),
    .CLK(clk_sys),
    .ENA_6(ce_6m),
    .ENA_4(ce_4m),
    .ENA_1M79(ce_1m79)
);

///////////////////   VIDEO   ///////////////////
// The blanking comes one pixel after the picture
reg [7:0] rgb_q;
always @(posedge clk_sys) begin
    if (ce_6m) rgb_q <= {r, g, b};
end

mist_dual_video #(
    .COLOR_DEPTH(3),
    .OUT_COLOR_DEPTH(VGA_BITS),
    .USE_BLANKS(1'b1),
    .BIG_OSD(BIG_OSD),
    .SD_HCNT_WIDTH(10))
mist_video(
    .clk_sys(clk_vid),
    .SPI_SCK(SPI_SCK),
    .SPI_SS3(SPI_SS3),
    .SPI_DI(SPI_DI),
    .R(rgb_q[7:5]),
    .G(rgb_q[4:2]),
    .B({rgb_q[1:0], 1'b0}),
    .HBlank(hb),
    .VBlank(vb),
    .HSync(~hs),
    .VSync(~vs),
    .rotate({~flip,rotate}), // OSD-only
    .rotate_screen(rotate_screen),
    .rotate_hfilter(rotate_filter),
    .rotate_vfilter(1'b1),
    .scandoubler_disable(scandoublerD),
    .scanlines(scanlines),
    .ce_divider(4'h7),
    .blend(blend),
    .ypbpr(ypbpr),
    .no_csync(no_csync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),

    .clk_sdram(clk_vid),
    .sdram_init(~pll_locked),
    .SDRAM_A(SDRAM_A),
    .SDRAM_DQ(SDRAM_DQ),
    .SDRAM_DQML(SDRAM_DQML),
    .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_nWE(SDRAM_nWE),
    .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_nRAS(SDRAM_nRAS),
    .SDRAM_nCS(SDRAM_nCS),
    .SDRAM_BA(SDRAM_BA)
);

///////////////////   AUDIO   ///////////////////
// The sound chip has one output for its three voices, one after the other in each 64 pixels.
// Their average, as the samples of the DAC would take one or the other and whistle at 2.25 kHz
reg [5:0] avg_cnt = 6'd0;
reg [15:0] avg_sum = 16'd0;
reg [15:0] audio_avg = 16'd0;
always @(posedge clk_sys) begin
    if (ce_6m) begin
        avg_cnt <= avg_cnt + 6'd1;
        if (&avg_cnt) begin
            audio_avg <= avg_sum + audio;
            avg_sum <= 16'd0;
        end else begin
            avg_sum <= avg_sum + audio;
        end
    end
end

`ifdef I2S_AUDIO
i2s i2s (
    .reset(1'b0),
    .clk(clk_vid),
    .clk_rate(32'd48_000_000),
    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),
    .left_chan({2'd0, audio_avg[15:2]}),
    .right_chan({2'd0, audio_avg[15:2]})
);
`endif

///////////////////   CONTROLS   ///////////////////
wire m_up, m_down, m_left, m_right, m_fireA, m_fireB, m_fireC, m_fireD, m_fireE, m_fireF;
wire m_up2, m_down2, m_left2, m_right2, m_fire2A, m_fire2B, m_fire2C, m_fire2D, m_fire2E, m_fire2F;
wire m_tilt, m_coin1, m_coin2, m_coin3, m_coin4, m_one_player, m_two_players, m_three_players, m_four_players;

arcade_inputs #(
    .START1(10),
    .START2(12),
    .COIN1(11))
inputs(
    .clk(clk_sys),
    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_code(key_code),
    .joystick_0(joystick_0),
    .joystick_1(joystick_1),
    .rotate(rotate),
    .orientation({~flip, ~mod_ponp ^ |rotate_screen}),
    .joyswap(1'b0),
    .oneplayer(1'b1),
    .controls({m_tilt, m_coin4, m_coin3, m_coin2, m_coin1, m_four_players, m_three_players, m_two_players, m_one_player}),
    .player1({m_fireF, m_fireE, m_fireD, m_fireC, m_fireB, m_fireA, m_up, m_down, m_left, m_right}),
    .player2({m_fire2F, m_fire2E, m_fire2D, m_fire2C, m_fire2B, m_fire2A, m_up2, m_down2, m_left2, m_right2})
);

endmodule
