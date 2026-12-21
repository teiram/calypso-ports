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

module aquarius_calypso(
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
localparam CONF_STR = {
    "AQUARIUS;;",
    `SEP
    "F1,BIN,Load Cartridge;",
    "F2,CAQ,Load Tape;",
    "S0U,DSK,CP/M Disk A;",
    "S1U,DSK,CP/M Disk B;",
    "S2U,QD,Quick Disk 1;",
    "S3U,QD,Quick Disk 2;",
    "O4,Tape Input,File,Audio;",
    "O5,Tape Sound,Yes,No;",
    `SEP
    "O23,Scanlines,Off,25%,50%,75%;",
    `SEP
    "OC,Model,Aquarius,Aquarius II;",
    "O78,RAM expansion,16KB,32KB,None,4KB;",
    "O9,CP/M Cartridge,Off,On;",
    "OAB,Screen,Auto,40 columns,80 columns;",
    `SEP
    "T0,Reset;",
    `SEP
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};


/////////////////  CLOCKS  ////////////////////////
wire clk_sys;
wire clk_sdram; // clk_sys, 2 ns earlier
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_sys),
    .c1(clk_sdram),
    .locked(pll_locked)
);

reg ce_3m5;
reg ce_1m7;
reg ce_3k33;

always @(negedge clk_sys) begin 
    reg  [4:0] clk_div;
    reg [14:0] clk_div2;

    clk_div <= clk_div + 1'd1;
    ce_1m7 <= !clk_div[4:0];
    ce_3m5 <= !clk_div[3:0];
    
    clk_div2 <= clk_div2 + 1'd1;
    if(clk_div2 >= 17187) clk_div2 <= 0;
    ce_3k33 <= !clk_div2;
end

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire [31:0] joy0, joy1;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [24:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire scandoubler_disable;
wire no_csync;
wire ypbpr;

wire [31:0] img_ext;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [31:0] sd_lba;
wire [3:0] sd_rd;
wire [3:0] sd_wr;
wire sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din;
wire sd_buff_wr;
wire [3:0] img_mounted;
wire [63:0] img_size;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(4),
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

    .sd_conf(1'b0),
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
    .ioctl_fileext(img_ext),
    .ioctl_download(ioctl_download),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout)
);

/////////////////  RESET  /////////////////////////
// The computer starts again when the model or the CP/M cartridge change
reg cpm_enable = 0;
reg model2 = 0;
reg [7:0] change_cnt = 0;
wire change = |change_cnt;

always @(posedge clk_sys) begin
    cpm_enable <= status[9];
    model2 <= status[12];
    if (cpm_enable != status[9] || model2 != status[12]) change_cnt <= 8'hFF;
    else if (change) change_cnt <= change_cnt - 1'd1;
end

wire reset = status[0] | buttons[1] | change;
reg ram_clear = 0;
reg cpu_reset = 1;
always @(posedge clk_sys) cpu_reset <= reset || ram_clear || (ioctl_download && (ioctl_index == 1));

reg rom_loaded = 0;
always @(posedge clk_sys) begin
    if(ioctl_download && (ioctl_index == 1)) rom_loaded <= 1;
    if(reset) rom_loaded <= 0;
end

// Extended BASIC of the Aquarius II at 2000 - 2FFF, the last 4 KB of a ROM file of 12 KB.
// The CP/M cartridge has RAM there.
reg ext_loaded = 0;
reg mainrom_last = 0;

always @(posedge clk_sys) begin
    mainrom_last <= mainrom_download;
    if (mainrom_download & ~mainrom_last) ext_loaded <= 0;
    else if (mainrom_download & ioctl_wr & ioctl_addr[13]) ext_loaded <= 1;
end

wire ext_enable = model2 & ext_loaded & ~cpm_enable;

// The ROM expects the RAM at 0 in the BOOT screen: with garbage in $380C it
// does not read the keyboard. Clear 3000-BFFF after loading the ROM.
reg [15:0] clear_addr;
reg [4:0] clear_cnt;
wire clear_we = ram_clear & ~ioctl_download & (clear_cnt[4:3] == 2'b01);

always @(posedge clk_sys) begin
    if (mainrom_download) begin
        ram_clear <= 1;
        clear_addr <= 16'h3000;
        clear_cnt <= 0;
    end else if (ioctl_download) begin
        clear_cnt <= 0;
    end else if (ram_clear) begin
        clear_cnt <= clear_cnt + 1'd1;
        if (&clear_cnt) begin
            clear_addr <= clear_addr + 1'd1;
            if (clear_addr == 16'hBFFF) ram_clear <= 0;
        end
    end
end

// CPU control signals
wire [15:0] cpu_addr;
wire [7:0] cpu_din;
wire [7:0] cpu_dout;
wire cpu_rd_n;
wire cpu_wr_n;
wire cpu_mreq_n;
wire cpu_rfsh_n;
wire cpu_m1_n;
wire cpu_iorq_n;
wire mem_wr = ~cpu_mreq_n & ~cpu_wr_n;
wire io_wr = ~cpu_iorq_n & cpu_m1_n & ~cpu_wr_n;
wire io_rd = ~cpu_iorq_n & cpu_m1_n & ~cpu_rd_n;

// CP/M cartridge
wire [15:0] mem_addr;
wire cart_bank;
wire cart_rom_sel;
wire [7:0] cart_rom_data;
wire cpm_mode;
wire [11:0] cart_vram_addr;
wire [7:0] cart_vram_data;
wire cart_beep;
wire keyboard_sel;
wire [7:0] keyboard_dout;
wire floppy_sel;
wire [7:0] floppy_dout;
wire quickdisk_sel;
wire [7:0] quickdisk_dout;

wire ce_3m5_gated = (mainrom_download | tape_download) ? 1'b0 : ce_3m5;

T80s T80s(
    .RESET_n(~cpu_reset),
    .CLK(clk_sys),
    .CEN(ce_3m5_gated),
    .RFSH_n(cpu_rfsh_n),
    .IORQ_n(cpu_iorq_n),
    .M1_n(cpu_m1_n),
    .MREQ_n(cpu_mreq_n),
    .RD_n(cpu_rd_n), 
    .WR_n(cpu_wr_n),
    .A(cpu_addr),
    .DI(io_rd & quickdisk_sel ? quickdisk_dout : io_rd & floppy_sel ? floppy_dout : io_rd & keyboard_sel ? keyboard_dout : cpu_din),
    .DO(cpu_dout)
);

/////////////////  Memory  ////////////////////////
wire ram_we, ext_we;
wire [7:0] ram_dout;
wire [7:0] ram_din;

reg [22:0] sdram_addr;
wire [15:0] sdram_din;
wire [15:0] sdram_dout;
wire sdram_rd;
wire sdram_we;
wire sdram_ready;

wire mainrom_download = ioctl_download && ioctl_index[1:0] == 2'b00;
wire extrom_download = ioctl_download && ioctl_index[1:0] == 2'b01;
wire tape_download = ioctl_download && ioctl_index[1:0] == 2'b10;

wire cpu_memrq = ~cpu_mreq_n & (~cpu_rd_n | ~cpu_wr_n);

always @(*) begin
    if (mainrom_download)
        sdram_addr = {5'd0, ioctl_addr[13], 3'd0, ioctl_addr[13:0]}; // main ROM @ 00000 - 01FFF, extended BASIC @ 22000 - 22FFF
    else if (extrom_download)
        sdram_addr = {7'd0, 2'b11, ioctl_addr[13:0]};  // cartridge   @ 0C000 - 0FFFF
    else if (tape_download)
        sdram_addr = {6'd0, 1'b1, ioctl_addr[15:0]};   // tape write  @ 10000 - 1FFFF
    else if (ram_clear)
        sdram_addr = {7'd0, clear_addr};               // clear RAM   @ 03000 - 0BFFF
    else if (tape_req & ~cpu_memrq)
        sdram_addr = {6'd0, 1'b1, tape_addr[15:0]};    // tape read   @ 10000 - 1FFFF
    else
        sdram_addr = {5'd0, cart_bank | ext_sel, 1'b0, mem_addr}; // CPU         @ 00000 - 0FFFF, video bank @ 28000
end

// BASIC and the cartridges can not be written
wire ext_sel = ext_enable & (mem_addr[15:12] == 4'h2);
wire mem_ram = cpm_enable ? |mem_addr[15:13] : |mem_addr[15:13] & ~&mem_addr[15:14];

assign sdram_rd = ~(cpu_rd_n | cpu_mreq_n) | tape_req;
assign sdram_we = ioctl_wr | clear_we | (mem_wr & mem_ram & ~ext_sel);
assign sdram_din = ioctl_wr ? ioctl_dout : ram_clear ? 8'd0 : ram_din;
assign ram_dout = (cpu_rd_n | cpu_mreq_n) ? 8'hff : sdram_dout;
assign tape_data = sdram_dout;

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
    .clk(clk_sys),

    .wtbt(0),
    .addr(sdram_addr),
    .rd(sdram_rd),
    .dout(sdram_dout),
    .din(sdram_din),
    .we(sdram_we),
    .ready(sdram_ready)
);

wire [7:0] aquarius_rom_data = sdram_dout[7:0];
/*
main_rom main_rom(
    .clk(clk_sys),
    .addr(cpu_addr[12:0]),
    .data(aquarius_rom_data)
);
*/


/*
gen_dpram #(16,8) main_ram(
    .clock_a(clk_sys),
    .address_a({2'b11, ioctl_addr[13:0]}),
    .data_a(ioctl_dout),
    .wren_a((ioctl_index == 1) && ioctl_download && ioctl_wr),

    .clock_b(clk_sys),
    .address_b(cpu_addr),
    .data_b(ram_din),
    .enable_b(ce_3m5),
    .wren_b(ram_we | ext_we),
    .q_b(ram_dout)
);
*/

cpm_cart cpm_cart(
    .clk(clk_sys),
    .cen(ce_3m5),
    .reset(cpu_reset),
    .enable(cpm_enable),

    .cpu_addr(cpu_addr),
    .cpu_dout(cpu_dout),
    .mem_rd(~cpu_mreq_n & ~cpu_rd_n),
    .mem_wr(mem_wr),
    .io_wr(io_wr),

    .addr(mem_addr),
    .bank(cart_bank),
    .rom_sel(cart_rom_sel),
    .rom_data(cart_rom_data),
    .cpm_mode(cpm_mode),
    .beep(cart_beep),

    .vram_addr(cart_vram_addr),
    .vram_data(cart_vram_data)
);

assign keyboard_sel = cpm_enable & (cpu_addr[7:0] == 8'h08);

cpm_keyboard cpm_keyboard(
    .clk(clk_sys),
    .reset(cpu_reset),
    .enable(cpm_mode),

    .key_strobe(key_strobe),
    .key_pressed(key_pressed),
    .key_extended(key_extended),
    .key_code(key_code),

    .rd(keyboard_sel & io_rd),
    .dout(keyboard_dout)
);

assign floppy_sel = cpm_enable & (cpu_addr[7:3] == 5'b00010); // ports 10 - 17

wire [31:0] floppy_lba;
wire [1:0] floppy_rd, floppy_wr;
wire floppy_ack, floppy_buff_wr;
wire [8:0] floppy_buff_addr;
wire [7:0] floppy_buff_din;

cpm_floppy cpm_floppy(
    .clk(clk_sys),
    .cen(ce_3m5),
    .reset(cpu_reset),

    .sel(floppy_sel),
    .addr(cpu_addr[2:0]),
    .rd(io_rd),
    .wr(io_wr),
    .din(cpu_dout),
    .dout(floppy_dout),

    .img_mounted(img_mounted[1:0]),
    .img_size(img_size),

    .sd_lba(floppy_lba),
    .sd_rd(floppy_rd),
    .sd_wr(floppy_wr),
    .sd_ack(floppy_ack),
    .sd_buff_addr(floppy_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(floppy_buff_din),
    .sd_buff_wr(floppy_buff_wr)
);

// Quick Disk, for the cartridge with its DOS
assign quickdisk_sel = ~cpm_enable & (cpu_addr[7:2] == 6'b111001 | cpu_addr[7:2] == 6'b111010); // ports E4 - EB

wire [31:0] quickdisk_lba;
wire [1:0] quickdisk_rd, quickdisk_wr;
wire quickdisk_ack, quickdisk_buff_wr;
wire [8:0] quickdisk_buff_addr;
wire [7:0] quickdisk_buff_din;

quickdisk quickdisk(
    .clk(clk_sys),
    .cen(ce_3m5),
    .reset(cpu_reset),

    .sel(quickdisk_sel),
    .addr(cpu_addr[3:0]),
    .rd(io_rd),
    .wr(io_wr),
    .din(cpu_dout),
    .dout(quickdisk_dout),

    .img_mounted(img_mounted[3:2]),
    .img_size(img_size),

    .sd_lba(quickdisk_lba),
    .sd_rd(quickdisk_rd),
    .sd_wr(quickdisk_wr),
    .sd_ack(quickdisk_ack),
    .sd_buff_addr(quickdisk_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(quickdisk_buff_din),
    .sd_buff_wr(quickdisk_buff_wr)
);

// The two kinds of disk share the SD card
wire [1:0] mux_rd, mux_wr;

assign sd_rd = {{2{mux_rd[1]}} & quickdisk_rd, {2{mux_rd[0]}} & floppy_rd};
assign sd_wr = {{2{mux_wr[1]}} & quickdisk_wr, {2{mux_wr[0]}} & floppy_wr};

sd_mux sd_mux(
    .clk(clk_sys),
    .reset(1'b0),

    .lba0(floppy_lba),
    .rd0(|floppy_rd),
    .wr0(|floppy_wr),
    .din0(floppy_buff_din),
    .ack0(floppy_ack),
    .strobe0(floppy_buff_wr),
    .addr0(floppy_buff_addr),

    .lba1(quickdisk_lba),
    .rd1(|quickdisk_rd),
    .wr1(|quickdisk_wr),
    .din1(quickdisk_buff_din),
    .ack1(quickdisk_ack),
    .strobe1(quickdisk_buff_wr),
    .addr1(quickdisk_buff_addr),

    .sd_lba(sd_lba),
    .sd_rd(mux_rd),
    .sd_wr(mux_wr),
    .sd_din(sd_buff_din),
    .sd_ack(sd_ack),
    .sd_dout_strobe(sd_buff_wr),
    .sd_buff_addr(sd_buff_addr)
);

wire video_we;
wire cass_in, cass_out;
Pla1 Pla1(
    .CLK(clk_sys),
    .CEN(ce_3m5),
    .RST(cpu_reset),

    .CFG(status[8:7] + 2'd2),
    .CPM_EN(cpm_enable),
    .ROM2_EN(ext_enable),

    .ADDR(mem_addr),
    .CPU_IN(cpu_dout),
    .CPU_OUT(cpu_din),
    .MEMWR(mem_wr),
    .IOWR(io_wr),
    .IORD(io_rd),

    .VIDEO_WE(video_we),

    .DATA_ROM(aquarius_rom_data),
    .DATA_ROMPACK(ram_dout),
    .ROM_EN(rom_loaded),

    .EXT_WE(ext_we),
    .RAM_WE(ram_we),
    .RAM_IN(cart_rom_sel ? cart_rom_data : ram_dout),
    .RAM_OUT(ram_din),

    .KEY_VALUE(key_value),
    .PSG_IN(psg_dout),
    .PSG_SEL(psg_sel),
    .LED_OUT(LED[1]),
    .CASS_OUT(cass_out),
    .CASS_IN(status[4] ? TAPE_SOUND : cass_in),
    .VSYNC(vf)
);

////////////////////////////////////////////////////////

gen_dpram #(10,8) video_data(
    .clock_a(clk_sys),
    .enable_a(ce_3m5),
    .address_a(cpu_addr[9:0]),
    .wren_a(~cpu_addr[10] & video_we),
    .data_a(cpu_dout),

    .clock_b(clk_sys),
    .address_b(vd_addr),
    .q_b(vd_data)
);

gen_dpram #(10,8) video_color(
    .clock_a(clk_sys),
    .enable_a(ce_3m5),
    .address_a( cpu_addr[9:0]),
    .wren_a( cpu_addr[10] & video_we),
    .data_a( cpu_dout),

    .clock_b(clk_sys),
    .address_b(vd_addr),
    .q_b( vd_color)
);


wire [7:0] vd_data, vd_color;
wire [9:0] vd_addr;
wire vf;
wire [7:0] R,G,B;
wire HBlank,VBlank,HSync,VSync;
wire ce_pix;
wire ce_cnt;
wire [8:0] hcnt, vcnt;

video video(
    .clk_sys(clk_sys),
    .vf(vf),
    .video_addr(vd_addr),
    .video_data(vd_data),
    .video_color(vd_color),
    .ce_pix(ce_pix),
    .ce_cnt(ce_cnt),
    .hcnt(hcnt),
    .vcnt(vcnt),
    .R(R),
    .G(G),
    .B(B),
    .HBlank(HBlank),
    .VBlank(VBlank),
    .HSync(HSync),
    .VSync(VSync)
);

wire cpm_pixel;

cpm_video cpm_video(
    .clk(clk_sys),
    .ce_pix(ce_cnt),
    .hc(hcnt),
    .vc(vcnt),

    .vram_addr(cart_vram_addr),
    .vram_data(cart_vram_data),

    .pixel(cpm_pixel)
);

wire screen80 = status[10] ? 1'b0 : status[11] | (cpm_mode & cpm_enable);


////////////////////////////////////////////////////////

wire [7:0] psg_dout;
wire       psg_sel;
wire [9:0] audio_a, audio_b, audio_c;

ym2149 ym2149(
    .CLK(clk_sys),
    .CE(ce_1m7),
    .RESET(cpu_reset),

    .BDIR(psg_sel && !cpu_wr_n),
    .BC(psg_sel && (cpu_addr[0] || cpu_wr_n)),
    .DI(cpu_dout),
    .DO(psg_dout),

    .CHANNEL_A(audio_a[7:0]),
    .CHANNEL_B(audio_b[7:0]),
    .CHANNEL_C(audio_c[7:0]),

    .SEL(0),
    .MODE(0),

    .IOA_in(pad0),
    .IOB_in(pad1)
);

assign {audio_a[9:8], audio_b[9:8], audio_c[9:8]} = 0;
wire [1:0] cass_audio = status[5] ? 2'b00 : {cass_out, status[4] ? TAPE_SOUND : cass_in};
wire [9:0] audio_data = audio_a + audio_b + audio_c + {2'b00, cass_audio, 6'd0} + {3'd0, cart_beep, 6'd0};

////////////////////////////////////////////////////////

wire [7:0] pad0, pad1;

pad pad_0(.joy_in(joy0[9:0] | kbd_pad0), .pad_out(pad0));
pad pad_1(.joy_in(joy1[9:0] | kbd_pad1), .pad_out(pad1));

// include keyboard decoder
wire [7:0] key_value; // Pla1 <-> PS2_to_matrix

wire [9:0] kbd_pad0,kbd_pad1;
PS2_to_matrix PS2_to_matrix(
    .clk(clk_sys),
    .reset( cpu_reset),

    // Pla1 interface
    .sfrdatao(key_value),
    .addr(cpu_addr[15:8]),

    .pad0(kbd_pad0),
    .pad1(kbd_pad1),
    
    .psdatai(key_code),
    .psdataex(key_extended),
    .pspress(key_pressed),
    .psstate(key_strobe)
);

////////////////////////////////////////////////////////

reg tape_loaded = 0;
always @(posedge clk_sys) begin
    reg old_download;
    old_download <= ioctl_download;
    
    tape_loaded <= (old_download & ~ioctl_download && (ioctl_index == 2));
    if(cpu_reset) tape_loaded <= 0;
end

/*
gen_dpram #(16,8) tape_ram(
    .clock_a(clk_sys),
    .address_a(ioctl_addr[15:0]),
    .data_a(ioctl_dout),
    .wren_a((ioctl_index == 2) && ioctl_download && ioctl_wr),

    .clock_b(clk_sys),
    .address_b(tape_addr),
    .data_b(0),
    .wren_b(0),
    .q_b(tape_data)
);
*/

wire [7:0]  tape_data;
wire [15:0] tape_addr;
wire tape_req;

tape tape(
    .clk(clk_sys),
    .ce_tape(ce_3k33),
    .reset(cpu_reset),
    .sdram_available(~cpu_rfsh_n),
    .sdram_ready(sdram_ready),

    // Memory interface
    .data(tape_data),
    .addr(tape_addr),
    .length(ioctl_addr[15:0]),
    .req(tape_req),
    
    // Tape interface
    .loaded(tape_loaded),
    .out(cass_in)
);


`ifdef I2S_AUDIO
i2s i2s (
    .reset(1'b0),
    .clk(clk_sys),
    .clk_rate(32'd42_660_000),

    .sclk(I2S_BCK),
    .lrclk(I2S_LRCK),
    .sdata(I2S_DATA),

    .left_chan({~audio_data[9], audio_data[8:0], 6'b0}),
    .right_chan({~audio_data[9], audio_data[8:0], 6'b0})
);
`endif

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
    .R(screen80 ? {8{cpm_pixel}} : R),
    .G(screen80 ? {8{cpm_pixel}} : G),
    .B(screen80 ? {8{cpm_pixel}} : B),
    .HBlank(HBlank),
    .VBlank(VBlank),
    .HSync(~HSync),
    .VSync(~VSync),
    .VGA_R(VGA_R),
    .VGA_G(VGA_G),
    .VGA_B(VGA_B),
    .VGA_VS(VGA_VS),
    .VGA_HS(VGA_HS),
    .ce_divider(3'd3),
    .scandoubler_disable(scandoubler_disable),
    .no_csync(no_csync),
    .scanlines(status[3:2]),
    .ypbpr(ypbpr)
);


endmodule
