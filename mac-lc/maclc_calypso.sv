//============================================================================
//  Macintosh LC for the Calypso board, from MacLC_MiSTer by Dani Sarfati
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

module maclc_calypso(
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

    output PSRAM_CLK,
    inout [3:0] PSRAM_SIO,
    output PSRAM_CE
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
assign LED[1] = |sd_ack;
assign LED[7:2] = 6'd0;

`include "build_id.v"
parameter CONF_STR = {
    "MACLC;;",
    "F0,ROM,Load ROM;",
    "S0U,HDAIMGVHD,Mount SCSI Disk;",
    "S1U,NVR,Mount PRAM;",
    "S2U,DSKIMG,Mount Floppy;",
    `SEP
    "OBC,Memory,2 MB,4 MB,6 MB;",
    `SEP
    "T5,Interrupt (MacsBug);",
    "T6,Clear PRAM and Reset;",
    "T0,Reset;",
    "V,",`BUILD_VERSION,"-",`BUILD_DATE
};

localparam CLK_HZ = 32_500_000;
// 100.8 MHz, four times the pixel clock
localparam PSRAM_MHZ = 101;

// sd slots
localparam SD_DISK = 0;
localparam SD_PRAM = 1;
localparam SD_FLOPPY = 2;

/////////////////  CLOCKS  ////////////////////////

wire clk_sys;
wire clk_mem;
wire pll_locked;

pll pll(
    .inclk0(CLK12M),
    .c0(clk_mem),
    .c1(clk_sys),
    .locked(pll_locked)
);

// Switching VGA pins disturb the PSRAM reads, so clk_psram is exactly four times clk_vid,
// and clk_vid is 6.2 ns late: 5/8 of a clk_psram period, the middle of the range without
// errors on the board (4/8 to 6/8)
wire clk_vid;
wire clk_psram;
wire pll_video_locked;

pll_video pll_video(
    .inclk0(CLK12M),
    .c0(clk_vid),
    .c1(clk_psram),
    .locked(pll_video_locked)
);

reg [1:0] pll_locked_sync = 2'b00;
always @(posedge clk_sys)
    pll_locked_sync <= {pll_locked_sync[0], pll_locked};
wire pll_ok = pll_locked_sync[1];

/////////////////  IO  ///////////////////////////

wire [31:0] status;
wire [1:0] buttons;

wire ioctl_download;
wire [7:0] ioctl_index;
wire ioctl_wr;
wire [26:0] ioctl_addr;
wire [15:0] ioctl_dout;

wire key_pressed;
wire [7:0] key_code;
wire key_strobe;
wire key_extended;

wire [8:0] mouse_x;
wire [8:0] mouse_y;
wire [7:0] mouse_flags;
wire mouse_strobe;

wire [31:0] sd_lba;
wire [2:0] sd_rd;
wire [2:0] sd_wr;
wire [2:0] sd_ack;
wire [8:0] sd_byte_addr;
wire [7:0] sd_byte_dout;
wire [7:0] sd_byte_din;
wire sd_byte_wr;
wire [2:0] img_mounted;
wire [63:0] img_size;

user_io #(
    .STRLEN($size(CONF_STR)>>3),
    .SD_IMAGES(3),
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
    .buttons(buttons),

    .key_strobe(key_strobe),
    .key_code(key_code),
    .key_pressed(key_pressed),
    .key_extended(key_extended),

    .mouse_x(mouse_x),
    .mouse_y(mouse_y),
    .mouse_flags(mouse_flags),
    .mouse_strobe(mouse_strobe),

    .sd_sdhc(1'b1),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack_x(sd_ack),
    .sd_buff_addr(sd_byte_addr),
    .sd_dout(sd_byte_dout),
    .sd_dout_strobe(sd_byte_wr),
    .sd_din(sd_byte_din),

    .img_mounted(img_mounted),
    .img_size(img_size)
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

// the core detects toggles, user_io gives one clock strobes
reg key_toggle = 1'b0;
reg mouse_toggle = 1'b0;
always @(posedge clk_sys) begin
    if (key_strobe)
        key_toggle <= ~key_toggle;
    if (mouse_strobe)
        mouse_toggle <= ~mouse_toggle;
end
wire [10:0] ps2_key = {key_toggle, key_pressed, key_extended, key_code};
wire [24:0] ps2_mouse = {mouse_toggle, mouse_y[7:0], mouse_x[7:0], mouse_flags};

// sector data: bytes in user_io, 16-bit words in the core (even byte low)
wire [15:0] disk_buff_din [0:1];
wire [15:0] pram_buff_din;
wire [7:0] sd_buff_addr = sd_byte_addr[8:1];
wire [15:0] sd_buff_din = sd_ack[SD_PRAM] ? pram_buff_din : disk_buff_din[0];
wire sd_buff_wr = sd_byte_wr & sd_byte_addr[0];
wire [7:0] floppy_buff_din;
assign sd_byte_din = sd_ack[SD_FLOPPY] ? floppy_buff_din :
                     sd_byte_addr[0] ? sd_buff_din[15:8] : sd_buff_din[7:0];

reg [7:0] sd_even;
always @(posedge clk_sys)
    if (sd_byte_wr & ~sd_byte_addr[0])
        sd_even <= sd_byte_dout;
wire [15:0] sd_buff_dout = {sd_byte_dout, sd_even};

// user_io serves the highest slot first
wire [31:0] disk_lba [0:1];
wire [31:0] floppy_lba;
assign sd_lba = (sd_rd[SD_FLOPPY] | sd_wr[SD_FLOPPY]) ? floppy_lba :
                (sd_rd[SD_PRAM] | sd_wr[SD_PRAM]) ? 32'd0 : disk_lba[0];

/////////////////  RESET  /////////////////////////

wire clk8_en_p;
wire pram_restart;
wire rom_download = ioctl_download && ioctl_index == 8'd0;
wire user_reset = status[0] | buttons[1] | pram_restart;

// nothing runs before the ROM is in the SDRAM
reg rom_loaded = 1'b0;
reg [15:0] reset_cnt = 16'hffff;
reg n_reset = 1'b0;
always @(posedge clk_sys) begin
    if (rom_download)
        rom_loaded <= 1'b1;

    if (clk8_en_p) begin
        if (~pll_ok | ~rom_loaded | rom_download | user_reset) begin
            reset_cnt <= 16'hffff;
            n_reset <= 1'b0;
        end else if (reset_cnt != 16'd0) begin
            reset_cnt <= reset_cnt - 16'd1;
        end else begin
            n_reset <= 1'b1;
        end
    end
end

///////////////////   CORE   ///////////////////

// V8 RAM configuration: 2 MB on the board, and no SIMMs, 2 MB or 4 MB. It changes only
// in reset.
reg [7:0] ram_cfg = 8'h24;
always @(posedge clk_sys) begin
    if (!n_reset) begin
        case (status[12:11])
            2'd1:    ram_cfg <= 8'h64;
            2'd2:    ram_cfg <= 8'ha4;
            default: ram_cfg <= 8'h24;
        endcase
    end
end
// monitor sense: 640x480 VGA
localparam [3:0] MONITOR_ID = 4'h6;

wire clk8;
wire clk8_en_n;
wire clk16_en_p;
wire clk16_en_n;
wire scsi_pclk_en;

v8_clocks v8_clocks(
    .clk_sys(clk_sys),
    .reset(~n_reset),
    .scsi_pclk_en(scsi_pclk_en)
);

// ---- CPU ----

wire _cpuReset;
wire _cpuAS;
wire _cpuUDS;
wire _cpuLDS;
wire _cpuRW;
wire _cpuVMA;
wire [2:0] cpuFC;
wire [31:0] tg68_a;
wire [31:0] cpuAddr = {tg68_a[31:1], 1'b0};
wire [15:0] cpuDataOut;
wire cpuLongword;
wire E_rising;
wire E_falling;

wire cpuBusControl;
wire dioBusControl;
wire [21:0] dskReadAddrInt;
wire dsk_slot_int;
wire memoryLatch;
wire selectRAM;
wire selectROM;
wire selectVRAM;
wire selectSCSI;
wire selectSCSIDMA;
wire selectSCC;
wire selectIWM;
wire selectVIA;
wire selectASC;
wire selectAriel;
wire selectPseudoVIA;
wire selectUnmapped;
wire scsiDREQ;
wire vram_hold;

wire io_space = cpuAddr[23:21] == 3'b111;

// CPU space: interrupt acknowledges are autovectored, everything else is a bus
// error (the ROM probes the hardware with it)
wire cpu_space = cpuFC == 3'b111;
wire iack = cpu_space && cpuAddr[19:16] == 4'hf;
wire bad_cpu_space = cpu_space && !iack;

// Empty PDS slot ($F1-$FE in 32-bit mode): acknowledged, reads $FFFF
wire slot_space = cpuAddr[31:24] >= 8'hf1 && cpuAddr[31:24] <= 8'hfe;

// DTACK at the start of a CPU memory slot. VRAM writes also wait for room in the
// frame buffer FIFO.
wire vram_stall = selectVRAM & ~_cpuRW & vram_hold;
reg dtack_en;
reg slot_start;
always @(posedge clk_sys) begin
    if (!_cpuReset) begin
        dtack_en <= 1'b0;
    end else begin
        slot_start <= memoryLatch;
        if (_cpuAS)
            dtack_en <= 1'b0;
        else if ((cpuBusControl & slot_start & ~vram_stall) | (!selectROM & !selectRAM & !selectVRAM))
            dtack_en <= 1'b1;
    end
end

// SCSI pseudo-DMA waits for the 5380, with a bus error after 250 ms: the ROM's
// blind transfers rely on it
localparam [22:0] SDMA_TIMEOUT = CLK_HZ/4;
reg [22:0] sdma_cnt;
reg sdma_berr;
always @(posedge clk_sys) begin
    if (!_cpuReset || _cpuAS) begin
        sdma_cnt <= 23'd0;
        sdma_berr <= 1'b0;
    end else if (selectSCSIDMA) begin
        if (scsiDREQ)
            sdma_cnt <= 23'd0;
        else if (sdma_cnt == SDMA_TIMEOUT)
            sdma_berr <= 1'b1;
        else
            sdma_cnt <= sdma_cnt + 23'd1;
    end
end

// the rest of the I/O space runs on the 6800 bus cycle (E clock)
wire periph_cycle = !_cpuAS && io_space && !selectVRAM && !selectSCSIDMA;
wire _cpuVPA = iack ? 1'b0 : (bad_cpu_space || slot_space) ? 1'b1 : ~periph_cycle;
wire _cpuDTACK = bad_cpu_space ? 1'b1 :
                 (slot_space && !_cpuAS) ? 1'b0 :
                 selectSCSIDMA ? ~scsiDREQ :
                 !(!_cpuAS && (!io_space || selectVRAM) && dtack_en);
wire cpu_berr = (bad_cpu_space && !_cpuAS) || sdma_berr;

// Programmer's switch: level 7 interrupt, dropped when acknowledged or after 2 ms
wire [2:0] _cpuIPL;
reg nmi = 1'b0;
reg old_nmi_button = 1'b0;
reg [15:0] nmi_cnt;
always @(posedge clk_sys) begin
    old_nmi_button <= status[5];
    if (status[5] & ~old_nmi_button) begin
        nmi <= 1'b1;
        nmi_cnt <= 16'hffff;
    end else if (nmi) begin
        nmi_cnt <= nmi_cnt - 16'd1;
        if ((iack && cpuAddr[3:1] == 3'b111) || nmi_cnt == 16'd0)
            nmi <= 1'b0;
    end
end

// Peripheral reads are registered (see maclc.sdc): the E cycle leaves time for it
wire [15:0] bus_din;
reg [15:0] periph_din_reg;
always @(posedge clk_sys)
    periph_din_reg <= bus_din;
wire periph_read = periph_cycle && !iack && !bad_cpu_space && !slot_space;
wire [15:0] cpu_din = slot_space ? 16'hffff : periph_read ? periph_din_reg : bus_din;

tg68k tg68k(
    .clk(clk_sys),
    .reset(!_cpuReset),
    .phi1(clk16_en_p),
    .phi2(clk16_en_n),
    .cpu(2'b11),

    .dtack_n(_cpuDTACK),
    .rw_n(_cpuRW),
    .as_n(_cpuAS),
    .uds_n(_cpuUDS),
    .lds_n(_cpuLDS),
    .fc(cpuFC),
    .reset_n(),

    .E(),
    .E_div(1'b1),
    .E_PosClkEn(E_falling),
    .E_NegClkEn(E_rising),
    .vma_n(_cpuVMA),
    .vpa_n(_cpuVPA),

    .br_n(1'b1),
    .bg_n(),
    .bgack_n(1'b1),

    .ipl(nmi ? 3'b000 : _cpuIPL),
    .berr(cpu_berr),
    .din(cpu_din),
    .dout(cpuDataOut),
    .longword(cpuLongword),
    .addr(tg68_a)
);

// ---- Address decoder and bus slots ----

wire [22:0] memoryAddr;
wire _memoryUDS;
wire _memoryLDS;
wire _romOE;
wire _ramOE;
wire _ramWE;
wire memoryOverlayOn;
wire [7:0] v8_ram_config;
wire v8_ram_configured;
wire [10:0] words_per_line;
wire [17:0] vram_waddr;
wire vram_we;

addrController_top addrController(
    .clk(clk_sys),
    .clk8(clk8),
    .clk8_en_p(clk8_en_p),
    .clk8_en_n(clk8_en_n),
    .clk16_en_p(clk16_en_p),
    .clk16_en_n(clk16_en_n),

    ._cpuReset(_cpuReset),
    .cpuAddr(cpuAddr),
    ._cpuUDS(_cpuUDS),
    ._cpuLDS(_cpuLDS),
    ._cpuRW(_cpuRW),
    ._cpuAS(_cpuAS),
    .cpuFC(cpuFC),

    .ram_config(v8_ram_config),
    .ram_config_phys(ram_cfg),
    .ram_configured(v8_ram_configured),

    .memoryAddr(memoryAddr),
    .memoryLatch(memoryLatch),
    ._memoryUDS(_memoryUDS),
    ._memoryLDS(_memoryLDS),
    ._romOE(_romOE),
    ._ramOE(_ramOE),
    ._ramWE(_ramWE),
    .dioBusControl(dioBusControl),
    .cpuBusControl(cpuBusControl),

    .selectSCSI(selectSCSI),
    .selectSCSIDMA(selectSCSIDMA),
    .selectSCC(selectSCC),
    .selectIWM(selectIWM),
    .selectVIA(selectVIA),
    .selectASC(selectASC),
    .selectRAM(selectRAM),
    .selectROM(selectROM),
    .selectAriel(selectAriel),
    .selectPseudoVIA(selectPseudoVIA),
    .selectVRAM(selectVRAM),
    .selectUnmapped(selectUnmapped),

    .words_per_line(words_per_line),
    .vram_waddr(vram_waddr),
    .vram_we(vram_we),
    .memoryOverlayOn(memoryOverlayOn),
    .overlay_trigger_addr(),

    .dskReadAddrInt(dskReadAddrInt),
    .dskReadAckInt(dsk_slot_int),
    .dskReadAddrExt(22'd0),
    .dskReadAckExt()
);

// ---- Peripherals ----

wire vblank_sys;
wire hblank_sys;
wire [7:0] pvia_dout;
wire pvia_irq;
wire [7:0] video_config;
wire asc_irq;

pseudovia pseudovia(
    .clk_sys(clk_sys),
    .reset(~n_reset),
    .addr(tg68_a[12:0]),
    .data_in(cpuDataOut[7:0]),
    .data_out(pvia_dout),
    .we(selectPseudoVIA && !_cpuRW && cpuBusControl),
    .req(selectPseudoVIA && cpuBusControl),

    .vblank_irq(vblank_sys),
    .slot_irq(1'b0),
    .asc_irq(asc_irq),
    // the LC doesn't deliver the 5380 flags here: System 7 crashes with them
    .scsi_irq(1'b0),
    .scsi_drq(1'b0),
    .irq_out(pvia_irq),

    .ram_config(ram_cfg),
    .monitor_id(MONITOR_ID),
    .video_config(video_config),
    .ram_config_out(v8_ram_config),
    .ram_configured(v8_ram_configured)
);

wire [7:0] asc_dout;
wire signed [15:0] audio_l;
wire signed [15:0] audio_r;

asc asc(
    .clk(clk_sys),
    .reset(~n_reset),
    .cs(selectASC),
    .addr(tg68_a[11:0]),
    .data_in(cpuDataOut),
    .data_out(asc_dout),
    .we(!_cpuRW && cpuBusControl),
    .cpu_as_n(_cpuAS),
    .uds_n(_cpuUDS),
    .lds_n(_cpuLDS),

    .sample_l(audio_l),
    .sample_r(audio_r),
    .sample_tick(),
    .irq(asc_irq)
);

wire [7:0] ariel_dout;
wire [7:0] palette_addr;
wire [23:0] palette_data;

ariel_ramdac ariel(
    .clk_sys(clk_sys),
    .clk_pix(clk_vid),
    .reset(~n_reset),
    .reg_addr(cpuAddr[10:0]),
    .uds_n(_cpuUDS),
    .lds_n(_cpuLDS),
    .data_in(cpuDataOut[7:0]),
    .data_out(ariel_dout),
    .we(selectAriel && !_cpuRW && cpuBusControl),
    .req(selectAriel && cpuBusControl),
    .mem_latch(memoryLatch),
    .cpu_as_n(_cpuAS),

    .pixel_index(palette_addr),
    .rgb_out(palette_data),
    .ariel_written()
);

wire [7:0] pram_load_addr;
wire [7:0] pram_load_data;
wire pram_load_wr;
wire [7:0] pram_save_addr;
wire [7:0] pram_save_data;
wire pram_wr;
wire pram_ready;

pram_save #(
    .CLK_HZ(CLK_HZ))
pram_save(
    .clk(clk_sys),
    .reset(~pll_ok),

    .machine_reset(~n_reset),
    .clear(status[6]),
    .restart(pram_restart),

    .img_mounted(img_mounted[SD_PRAM]),
    .img_present(img_size != 64'd0),
    .sd_rd(sd_rd[SD_PRAM]),
    .sd_wr(sd_wr[SD_PRAM]),
    .sd_ack(sd_ack[SD_PRAM]),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(pram_buff_din),
    .sd_buff_wr(sd_buff_wr),

    .load_wr(pram_load_wr),
    .load_addr(pram_load_addr),
    .load_data(pram_load_data),
    .save_addr(pram_save_addr),
    .save_data(pram_save_data),
    .pram_wr(pram_wr),
    .ready(pram_ready)
);

// ---- Floppy drive: image on the SD card ----

wire disk_insert;
wire disk_sides;
wire disk_mfm;
wire disk_hd;
wire disk_wp;
wire [1:0] disk_eject;
wire iwm_write_mode;
wire iwm_write_stb;
wire [7:0] iwm_write_byte;
wire ism_write_mode;
wire ism_write_hold;
wire ism_write_stb;
wire [7:0] ism_write_byte;
wire ism_write_mark;
wire ism_write_crc;
wire dskReadAckInt;
wire floppy_bad;
wire [7:0] floppy_data;

floppy_sd #(
    .CLK_HZ(CLK_HZ))
floppy_sd(
    .clk(clk_sys),
    .reset(~pll_ok),

    .img_mounted(img_mounted[SD_FLOPPY]),
    .img_size(img_size),
    .sd_rd(sd_rd[SD_FLOPPY]),
    .sd_wr(sd_wr[SD_FLOPPY]),
    .sd_ack(sd_ack[SD_FLOPPY]),
    .sd_lba(floppy_lba),
    .sd_buff_addr(sd_byte_addr),
    .sd_buff_dout(sd_byte_dout),
    .sd_buff_din(floppy_buff_din),
    .sd_buff_wr(sd_byte_wr),

    .insert(disk_insert),
    .sides(disk_sides),
    .mfm(disk_mfm),
    .hd(disk_hd),
    .wp(disk_wp),
    .eject(disk_eject[0]),
    .addr(dskReadAddrInt),
    .slot(dsk_slot_int),
    .ack(dskReadAckInt),
    .bad(floppy_bad),
    .data(floppy_data),
    .wr_mode(iwm_write_mode),
    .wr_stb(iwm_write_stb),
    .wr_byte(iwm_write_byte),
    .mfm_wr_mode(ism_write_mode),
    .mfm_wr_hold(ism_write_hold),
    .mfm_wr_stb(ism_write_stb),
    .mfm_wr_byte(ism_write_byte),
    .mfm_wr_mark(ism_write_mark),
    .mfm_wr_crc(ism_write_crc)
);

wire [15:0] memoryDataOut;
wire [15:0] memoryDataIn;
wire [1:0] disk_rd;
wire [1:0] disk_wr;
assign sd_rd[SD_DISK] = disk_rd[0];
assign sd_wr[SD_DISK] = disk_wr[0];

dataController_top dataController(
    .clk32(clk_sys),
    .clk8_en_p(clk8_en_p),
    .clk8_en_n(clk8_en_n),
    .scsi_pclk_en(scsi_pclk_en),
    .E_rising(E_rising),
    .E_falling(E_falling),

    ._systemReset(n_reset),
    .pseudovia_irq(pvia_irq),
    ._cpuReset(_cpuReset),
    ._cpuIPL(_cpuIPL),
    ._cpuUDS(_cpuUDS),
    ._cpuLDS(_cpuLDS),
    ._cpuRW(_cpuRW),
    ._cpuVMA(_cpuVMA),
    .cpuDataIn(cpuDataOut),
    .cpuDataOut(bus_din),
    .cpuAddrRegHi(cpuAddr[12:9]),
    .cpuAddrRegMid(cpuAddr[6:4]),
    .cpuAddrRegLo(cpuAddr[2:1]),
    .cpuLongword(cpuLongword),

    .selectSCSI(selectSCSI),
    .selectSCSIDMA(selectSCSIDMA),
    .scsiDREQ(scsiDREQ),
    .scsiIRQ(),
    .selectSCC(selectSCC),
    .selectIWM(selectIWM),
    .selectVIA(selectVIA),
    .selectASC(selectASC),
    .asc_data_in(asc_dout),
    .selectAriel(selectAriel),
    .ariel_data_in(ariel_dout),
    .selectPseudoVIA(selectPseudoVIA),
    .pseudovia_data_in(pvia_dout),
    .selectUnmapped(selectUnmapped),

    .cpuBusControl(cpuBusControl),
    .memoryDataOut(memoryDataOut),
    .memoryDataIn(memoryDataIn),
    .memoryLatch(memoryLatch),

    .ps2_key(ps2_key),
    .capslock(),
    .ps2_mouse(ps2_mouse),
    .serialIn(1'b1),
    .serialOut(),
    .serialCTS(1'b1),
    .serialRTS(),
    .timestamp(33'd0),

    ._hblank(~hblank_sys),
    ._vblank(~vblank_sys),
    .vid_alt(),

    // internal drive only, as on the LC
    .insertDisk({1'b0, disk_insert}),
    .diskSides({1'b0, disk_sides}),
    .diskWriteProtect({1'b1, disk_wp}),
    .diskMFM({1'b0, disk_mfm}),
    .diskHD({1'b0, disk_hd}),
    .diskEject(disk_eject),
    .diskMotor(),
    .diskAct(),
    .iwmWriteMode(iwm_write_mode),
    .iwmWriteStb(iwm_write_stb),
    .iwmWriteByte(iwm_write_byte),
    .ismWriteMode(ism_write_mode),
    .ismWriteHold(ism_write_hold),
    .ismWriteStb(ism_write_stb),
    .ismWriteByte(ism_write_byte),
    .ismWriteMark(ism_write_mark),
    .ismWriteCrc(ism_write_crc),
    .dskReadAddrInt(dskReadAddrInt),
    .dskReadAckInt(dskReadAckInt),
    .dskReadBadInt(floppy_bad),
    .dskReadAddrExt(),
    .dskReadAckExt(1'b0),

    .img_mounted({1'b0, img_mounted[SD_DISK]}),
    .img_size(img_size[40:9]),
    .io_lba(disk_lba),
    .io_rd(disk_rd),
    .io_wr(disk_wr),
    .io_ack({1'b0, sd_ack[SD_DISK]}),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_addr_hi(5'd0),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(disk_buff_din),
    .sd_buff_wr(sd_buff_wr),

    // no Toolbox, no CD-ROM
    .tb_mounted(1'b0),
    .tb_ack(1'b0),
    .cdtb_mounted(1'b0),
    .cdtb_ack(1'b0),
    .cd_enable(1'b0),
    .cd_img_mounted(1'b0),
    .cd_io_ack(1'b0),

    .pram_load_wr(pram_load_wr),
    .pram_load_addr(pram_load_addr),
    .pram_load_data(pram_load_data),
    .pram_save_addr(pram_save_addr),
    .pram_save_data(pram_save_data),
    .pram_wr_stb(pram_wr),
    .pram_ready(pram_ready)
);

// ---- SDRAM: RAM, ROM and the VRAM copy that the CPU reads ----

// ROM download, in the bus slot the CPU doesn't use
reg [17:0] rom_addr;
reg [15:0] rom_data;
reg rom_pending = 1'b0;
reg rom_we = 1'b0;
reg old_dio;
always @(posedge clk_sys) begin
    old_dio <= dioBusControl;
    if (!dioBusControl)
        rom_we <= rom_pending;
    if (old_dio && !dioBusControl && rom_we)
        rom_pending <= 1'b0;
    if (ioctl_wr && rom_download) begin
        rom_addr <= ioctl_addr[18:1];
        rom_data <= {ioctl_dout[7:0], ioctl_dout[15:8]};
        rom_pending <= 1'b1;
    end
end

wire rom_slot = rom_download && dioBusControl;
wire [22:0] sdram_addr = rom_slot ? {5'b01100, rom_addr} : memoryAddr;
wire [15:0] sdram_din = rom_slot ? rom_data : memoryDataOut;
wire [1:0] sdram_ds = rom_slot ? 2'b11 : {~_memoryUDS, ~_memoryLDS};
wire sdram_we = rom_slot ? rom_we : ~_ramWE;
wire sdram_oe = ~rom_slot & (~_ramOE | ~_romOE);
wire [15:0] sdram_dout;

// the extra slot reads the floppy track buffer
assign memoryDataIn = dioBusControl ? {8'h00, floppy_data} : sdram_dout;

// new initialisation (it keeps the contents) on a user reset
reg [3:0] sdram_init_cnt = 4'd0;
reg old_user_reset = 1'b0;
always @(posedge clk_sys) begin
    old_user_reset <= user_reset;
    if (user_reset && !old_user_reset && rom_loaded && !ioctl_download)
        sdram_init_cnt <= 4'd15;
    else if (sdram_init_cnt != 4'd0)
        sdram_init_cnt <= sdram_init_cnt - 4'd1;
end

assign SDRAM_CKE = 1'b1;

sdram sdram(
    .init(!pll_locked || sdram_init_cnt != 4'd0),
    .clk_64(clk_mem),
    .clk_8(clk8),

    .sd_clk(SDRAM_CLK),
    .sd_data(SDRAM_DQ),
    .sd_addr(SDRAM_A),
    .sd_dqm({SDRAM_DQMH, SDRAM_DQML}),
    .sd_cs(SDRAM_nCS),
    .sd_ba(SDRAM_BA),
    .sd_we(SDRAM_nWE),
    .sd_ras(SDRAM_nRAS),
    .sd_cas(SDRAM_nCAS),

    .din(sdram_din),
    .addr({1'b0, sdram_addr}),
    .ds(sdram_ds),
    .we(sdram_we),
    .oe(sdram_oe),
    .dout(sdram_dout)
);

///////////////////   VIDEO   ///////////////////

reg vid_reset_meta = 1'b1;
reg vid_reset = 1'b1;
always @(posedge clk_vid) begin
    vid_reset_meta <= ~n_reset | ~pll_video_locked;
    vid_reset <= vid_reset_meta;
end

wire hsync;
wire vsync;
wire hblank;
wire vblank;
wire [7:0] R;
wire [7:0] G;
wire [7:0] B;

wire line_t;
wire line_buf;
wire [17:0] line_base;
wire [9:0] line_words;
wire [9:0] linebuf_addr;
wire [15:0] linebuf_q;

maclc_v8_video v8_video(
    .clk_sys(clk_vid),
    .clk8_en_p(1'b0),
    .pix_ce(1'b1),
    .reset(vid_reset),

    .video_mode(video_config[2:0]),
    .monitor_id(MONITOR_ID),
    .test_bypass_vram(1'b0),
    .test_pattern_sel(2'd0),

    .hsync(hsync),
    .vsync(vsync),
    .hblank(hblank),
    .vblank(vblank),
    .vga_r(R),
    .vga_g(G),
    .vga_b(B),
    .de(),
    .ce_pix(),

    .palette_addr(palette_addr),
    .palette_data(palette_data),

    .words_per_line(words_per_line),
    .line_t(line_t),
    .line_buf(line_buf),
    .line_base(line_base),
    .line_words(line_words),
    .linebuf_addr(linebuf_addr),
    .linebuf_q(linebuf_q)
);

reg vblank_meta;
reg vblank_s;
reg hblank_meta;
reg hblank_s;
always @(posedge clk_sys) begin
    vblank_meta <= vblank;
    vblank_s <= vblank_meta;
    hblank_meta <= hblank;
    hblank_s <= hblank_meta;
end
assign vblank_sys = vblank_s;
assign hblank_sys = hblank_s;

// One write per bus cycle: vram_we repeats in every CPU slot, and the first one
// can come before the data strobes
reg vram_done;
wire vram_wr = vram_we & ~(_cpuUDS & _cpuLDS) & ~vram_done;
always @(posedge clk_sys) begin
    if (_cpuAS)
        vram_done <= 1'b0;
    else if (vram_wr)
        vram_done <= 1'b1;
end

vram_psram #(
    .MHZ(PSRAM_MHZ))
vram_psram(
    .clk(clk_psram),
    .init(~pll_video_locked),

    .wr_clk(clk_sys),
    .wr(vram_wr),
    .wr_addr(vram_waddr),
    .wr_data(memoryDataOut),
    .wr_be({~_cpuUDS, ~_cpuLDS}),
    .wr_hold(vram_hold),

    .vid_clk(clk_vid),
    .line_t(line_t),
    .line_buf(line_buf),
    .line_base(line_base),
    .line_words(line_words),
    .rd_addr(linebuf_addr),
    .rd_data(linebuf_q),

    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE)
);

wire [VGA_BITS-1:0] vga_r;
wire [VGA_BITS-1:0] vga_g;
wire [VGA_BITS-1:0] vga_b;
wire vga_hs;
wire vga_vs;

mist_video #(
    .COLOR_DEPTH(8),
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
    .HSync(~hsync),
    .VSync(~vsync),
    .VGA_R(vga_r),
    .VGA_G(vga_g),
    .VGA_B(vga_b),
    .VGA_VS(vga_vs),
    .VGA_HS(vga_hs),
    .ce_divider(3'd0),
    .scandoubler_disable(1'b1),
    .no_csync(1'b1),
    .scanlines(2'b00),
    .ypbpr(1'b0)
);

// I/O cell registers: the phase of clk_vid keeps these pins from switching when the
// PSRAM is sampled
reg [3*VGA_BITS+1:0] vga_pins;
always @(posedge clk_vid)
    vga_pins <= {vga_hs, vga_vs, vga_r, vga_g, vga_b};
assign {VGA_HS, VGA_VS, VGA_R, VGA_G, VGA_B} = vga_pins;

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
