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
wire hsync, vsync;

vga vga(
    .clk36m(clk_sys),
    .reset(reset),
    
    .col(),
    .row(),
    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank)
);

// whole-chip random data test with the common/psram controller: a pass
// writes every word, then reads every word back; the data comes from an LFSR
// seeded per pass. The first pass starts ~2.5 s after reset (the io
// controller's SPI traffic right after loading the core disturbs the PSRAM).
// LED[0] progress, LED[1] reading, LED[2] errors seen, LED[7:3] passes
psram #(.MHZ(108)) psram(
    .clk(clk_mem),
    .init(reset),

    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),

    .addr({psram_addr, 1'b0}),
    .din(psram_din),
    .dout(psram_dout),
    .wtbt(2'b11),
    .rd(psram_rd),
    .we(psram_we),
    .ready(psram_ready)
);

reg [21:0] psram_addr;
reg [15:0] psram_din;
wire [15:0] psram_dout;
reg psram_rd = 1'b0;
reg psram_we = 1'b0;
wire psram_ready;

typedef enum bit [2:0] {
    STATE_RESET,
    STATE_WRITE,
    STATE_WAIT_W,
    STATE_READ,
    STATE_WAIT_R,
    STATE_CHECK
} state_t;

state_t state = STATE_RESET;
reg [28:0] start_cnt = 'd0;
reg [31:0] lfsr;
reg [31:0] seed = 32'h1;
reg [15:0] passes = 'd0;
reg [15:0] error_count = 'd0;
reg [21:0] last_fail_addr;
reg [15:0] last_fail_expected;
reg [15:0] last_fail_actual;
reg have_err = 1'b0;
wire [15:0] pattern = lfsr[31:16] ^ lfsr[15:0];
wire [31:0] lfsr_next = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};

assign LED = {passes[4:0], have_err, state == STATE_READ || state == STATE_WAIT_R || state == STATE_CHECK, psram_addr[21]};

always @(posedge clk_mem) begin
    psram_we <= 1'b0;
    psram_rd <= 1'b0;
    if (reset) begin
        start_cnt   <= 'd0;
        state       <= STATE_RESET;
        seed        <= 32'h1;
        passes      <= 'd0;
        error_count <= 'd0;
        have_err    <= 1'b0;
    end else case (state)
        STATE_RESET: begin
            if (!start_cnt[28]) start_cnt <= start_cnt + 1'd1;
            else if (psram_ready) begin
                psram_addr <= 'd0;
                lfsr       <= seed;
                state      <= STATE_WRITE;
            end
        end
        STATE_WRITE: begin
            if (psram_ready) begin
                psram_din <= pattern;
                psram_we  <= 1'b1;
                state     <= STATE_WAIT_W;
            end
        end
        STATE_WAIT_W: begin
            if (!psram_ready && !psram_we) begin
                lfsr <= lfsr_next;
                psram_addr <= psram_addr + 1'd1;
                if (&psram_addr) begin
                    lfsr  <= seed;
                    state <= STATE_READ;
                end else
                    state <= STATE_WRITE;
            end
        end
        STATE_READ: begin
            if (psram_ready) begin
                psram_rd <= 1'b1;
                state    <= STATE_WAIT_R;
            end
        end
        STATE_WAIT_R: begin
            if (!psram_ready && !psram_rd) state <= STATE_CHECK;
        end
        STATE_CHECK: begin
            if (psram_ready) begin
                if (psram_dout != pattern) begin
                    if (~&error_count) error_count <= error_count + 1'd1;
                    have_err           <= 1'b1;
                    last_fail_addr     <= psram_addr;
                    last_fail_expected <= pattern;
                    last_fail_actual   <= psram_dout;
                end
                lfsr       <= lfsr_next;
                psram_addr <= psram_addr + 1'd1;
                if (&psram_addr) begin
                    passes <= passes + 1'd1;
                    seed   <= lfsr_next;
                    lfsr   <= lfsr_next;
                    state  <= STATE_WRITE;
                end else
                    state <= STATE_READ;
            end
        end
        default: state <= STATE_RESET;
    endcase
end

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
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd7),
    .scandoubler_disable(1'b1),
    .no_csync(no_csync),
    .scanlines(status[5:4]),
    .ypbpr(ypbpr)
);


endmodule
