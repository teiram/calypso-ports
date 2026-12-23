// Amstrad 6128 Plus, 464 Plus and GX4000: CPU, ASIC, memory, cartridge, tape and FDC.
//
// The Plus half of Amstrad_motherboard.v and Amstrad.sv of the MiSTer core, without the
// classic models and the snapshots.

module cpcplus_core(
    input clk,                    // 64 MHz
    input init,
    input reset_in,
    input [1:0] model,            // 1: GX4000, 2: 6128+, 3: 464+

    // files, already at the pace of the core
    input ioctl_download,
    input ioctl_wr,
    input [7:0] ioctl_index,
    input [24:0] ioctl_addr,
    input [7:0] ioctl_dout,
    output ioctl_busy,
    output cart_valid,

    // keyboard and joysticks
    input [10:0] ps2_key,
    input right_shift_mod,
    input keypad_mod,
    input [6:0] joy1,
    input [6:0] joy2,

    // disk images
    input fdc_fast,
    input [1:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    output fdc_motor,

    // tape
    input tape_in,
    output tape_cdt,              // signal of the CDT file
    output tape_out,
    output tape_motor,

    output [7:0] audio_l,
    output [7:0] audio_r,

    output ce_16,
    output hsync,
    output vsync,
    output hblank,
    output vblank,
    output [3:0] red,
    output [3:0] green,
    output [3:0] blue,

    inout [15:0] SDRAM_DQ,
    output [11:0] SDRAM_A,
    output SDRAM_DQML,
    output SDRAM_DQMH,
    output [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_CKE
);

/////////////////  CLOCK ENABLES  /////////////////

reg [2:0] div = 3'd0;
reg ce_ref;
reg ce_dot = 1'b0;

always @(posedge clk) begin
    div <= div + 3'd1;
    ce_ref <= (div == 3'd0);      // 8 MHz, a slot of the SDRAM
    ce_dot <= (div[1:0] == 2'd0);
end

assign ce_16 = ce_dot;

/////////////////  MODEL  /////////////////////////

reg [1:0] plus_model = 2'd2;
wire gx4000 = (plus_model == 2'd1);
wire has_fdc = (plus_model == 2'd2);
wire has_tape = (plus_model == 2'd3);

always @(posedge clk) if (reset) plus_model <= model;

/////////////////  RESET  /////////////////////////

localparam CART_BOOT = 8'h00;     // the file read when the core starts
localparam CART_FILE = 8'h01;
localparam TAPE_FILE = 8'h04;

wire cart_download = ioctl_download && (ioctl_index[5:0] == CART_BOOT[5:0] || ioctl_index[5:0] == CART_FILE[5:0]);
wire tape_download = ioctl_download && (ioctl_index[5:0] == TAPE_FILE[5:0]);

wire sdram_ready;
wire cart_busy;
// The io controller holds reset_in while it sends the first cartridge
wire loader_reset = ~sdram_ready;

reg reset = 1'b1;
reg [3:0] apply_cnt = 4'd0;

// The machine waits for the cartridge: without it there is no firmware
always @(posedge clk) begin
    if (cart_download | cart_busy) apply_cnt <= 4'd15;
    else if (apply_cnt != 4'd0) apply_cnt <= apply_cnt - 4'd1;
    reset <= reset_in | loader_reset | cart_download | (apply_cnt != 4'd0) | ~cart_valid;
end

/////////////////  CPU  ///////////////////////////

wire [15:0] A;
wire [7:0] D;
wire RD_n;
wire WR_n;
wire MREQ_n;
wire IORQ_n;
wire M1_n;

wire plus_ready;
wire cart_stall;
wire dma_ppi_wait;
wire plus_int_n;
wire phi_en_p;
wire phi_en_n;

// The board gives IORQ to the ASIC only with READY, except with A13 high
wire board_iorq_n = IORQ_n | (~plus_ready & ~A[13]) | reset;
wire io_rd = ~(RD_n | board_iorq_n);
wire io_wr = ~(WR_n | board_iorq_n);
wire mem_rd = ~(RD_n | MREQ_n);
wire mem_wr = ~(WR_n | MREQ_n);

wire [7:0] ram_dout;
wire [7:0] fdc_dout;
wire [7:0] cart_dout;
wire [7:0] asic_dout;
wire [7:0] vec_byte;
wire [7:0] crtc_dout;
wire [7:0] ppi_cpu_dout;
wire vec_valid;
wire asic_rd;
wire cart_own;

wire [7:0] cpu_din = vec_valid ? vec_byte :
                     asic_rd ? asic_dout :
                     cart_own ? cart_dout : (ram_dout & fdc_dout);

// The PPI and the CRTC hold their last byte until the end of an IN, and a port
// where nothing answers gives the last byte read from memory
wire cpu_in = M1_n & ~IORQ_n & ~RD_n;
wire [7:0] board_read_data = crtc_dout & ppi_cpu_dout;
reg [7:0] read_hold;
reg [7:0] memory_bus_byte;
reg [7:0] io_bus_byte;

wire bus_read = cpu_in & A[10] & (A != 16'hFD10);
wire open_read = bus_read & A[14] & A[11];
wire [7:0] cpu_data_bus = open_read ? memory_bus_byte :
                          cpu_din & ((bus_read & ~io_rd) ? read_hold : board_read_data);

// An IN from a write only port of the ASIC writes the last opcode byte
wire [7:0] plus_io_data = io_rd ? io_bus_byte : D;

always @(posedge clk) begin
    if (reset | ~cpu_in) read_hold <= 8'hFF;
    else if (io_rd) read_hold <= board_read_data;

    if (reset) io_bus_byte <= 8'hFF;
    else if (~M1_n & ~MREQ_n & ~RD_n) io_bus_byte <= cpu_data_bus;
end

T80pa CPU(
    .RESET_n(~reset),
    .CLK(clk),
    .CEN_p(phi_en_p),
    .CEN_n(phi_en_n),

    .A(A),
    .DO(D),
    .DI(cpu_data_bus),

    .RD_n(RD_n),
    .WR_n(WR_n),
    .IORQ_n(IORQ_n),
    .MREQ_n(MREQ_n),
    .M1_n(M1_n),

    .BUSRQ_n(1'b1),
    .INT_n(plus_int_n),
    .NMI_n(1'b1),
    .WAIT_n((plus_ready | (IORQ_n & MREQ_n)) & ~cart_stall & ~dma_ppi_wait)
);

/////////////////  ASIC: GATE ARRAY AND CRTC  /////

wire cclk_en_p;
wire cclk_en_n;
wire ras_n;
wire cas_n;
wire cpu_n;
wire ga_int_n;
wire dma_int_req;
wire asic_unlocked;
wire last_raster;
wire mode_update_en;
wire crtc_hs;
wire crtc_vs;
wire crtc_adj;
wire [6:0] crtc_vc;
wire [4:0] crtc_rc;
wire [13:0] crtc_ma;
wire [4:0] crtc_ra;
wire hwrap;
wire [1:0] ga_mode;
wire [4:0] ga_border;
wire [79:0] ga_inkr;
wire pal_wr;
wire [4:0] pal_wr_addr;
wire [4:0] pal_wr_data;

wire [7:0] reg_pri;
wire [7:0] reg_splt;
wire [7:0] reg_sscr;
wire [7:0] reg_ssa_hi;
wire [7:0] reg_ssa_lo;

assign plus_int_n = ga_int_n & ~dma_int_req;

asic_ga_timing asic_ga(
    .clk(clk),
    .cen_16(ce_dot),
    .fast(1'b0),
    .RESET_N(~reset),

    .A(A[15:14]),
    .D(plus_io_data),
    .MREQ_N(MREQ_n),
    .M1_N(M1_n),
    .RD_N(RD_n),
    .IORQ_N(board_iorq_n),
    .plus_unlocked(asic_unlocked),

    .HSYNC_I(crtc_hs),
    .VSYNC_I(crtc_vs),
    .pri(reg_pri),
    .crtc_line({crtc_vc[5:0], crtc_rc[2:0]}),
    .crtc_adj(crtc_adj),
    .intack(~M1_n & ~board_iorq_n),
    .int_last_raster(last_raster),

    .CCLK_EN_P(cclk_en_p),
    .CCLK_EN_N(cclk_en_n),
    .PHI_EN_N(phi_en_n),
    .PHI_EN_P(phi_en_p),
    .RAS_N(ras_n),
    .CAS_N(cas_n),
    .READY(plus_ready),
    .CPU_N(cpu_n),

    .HSYNC_O(hsync),
    .VSYNC_O(vsync),
    .INT_N(ga_int_n),
    .VBLANK(vblank),
    .ASIC_MODE_SYNC_EN(mode_update_en),

    .BORDER_O(ga_border),
    .INKR_O(ga_inkr),
    .GAMODE_O(ga_mode),
    .LEGACY_PAL_WR(pal_wr),
    .LEGACY_PAL_ADDR(pal_wr_addr),
    .LEGACY_PAL_DATA(pal_wr_data),

    .SNA_LOAD(1'b0),
    .SNA_INKSEL('0),
    .SNA_PALETTE('0),
    .SNA_CONFIG('0),
    .SNA_VSDELAY('0),
    .SNA_INTCNT('0),
    .SNA_INT('0),
    .SNA_LAST_RASTER('0),
    .SNA_VS('0),
    .SNA_HS('0)
);

reg [15:0] vidword;
wire [4:0] pal_raddr;
wire [11:0] pal_rdata;
wire spr_en;
wire [11:0] spr_rgb;

asic_video asic_vid(
    .CLOCK(clk),
    .CLKEN(cclk_en_n),
    .nRESET(~reset),

    .ENABLE(io_rd | io_wr),
    .nCS(A[14]),
    .R_nW(A[9]),
    .RS(A[8]),
    .DI(plus_io_data),
    .DO(crtc_dout),

    .HSYNC(crtc_hs),
    .VSYNC(crtc_vs),
    .MA(crtc_ma),
    .RA(crtc_ra),
    .LINE(crtc_vc),
    .ROW(crtc_rc),
    .ADJ(crtc_adj),

    .SPLT(reg_splt),
    .SSA({reg_ssa_hi[5:0], reg_ssa_lo}),
    .SSCR(reg_sscr),

    .PIXEN(ce_dot),
    .VIDEOD(vidword),
    .GAMODE(ga_mode),
    .MODE_UPDATE_EN(mode_update_en),
    .BORDER_I(ga_border),
    .INKR_I(ga_inkr),
    .RGB_R(red),
    .RGB_G(green),
    .RGB_B(blue),

    .HWRAP(hwrap),
    .SPR_EN(spr_en),
    .SPR_RGB(spr_rgb),

    .PAL_EN(1'b1),
    .PAL_ADDR(pal_raddr),
    .PAL_RGB(pal_rdata),

    .SNA_LOAD(1'b0),
    .SNA_ADDR('0),
    .SNA_REGS('0),
    .SNA_HCC('0),
    .SNA_LINE('0),
    .SNA_RASTER('0),
    .SNA_VTA('0),
    .SNA_HSW('0),
    .SNA_VSW('0),
    .SNA_VS('0),
    .SNA_HS('0),
    .SNA_ADJ('0),
    .SNA_MODE('0)
);

assign hblank = crtc_hs;

/////////////////  ASIC: REGISTER PAGE  ///////////

wire aspage_on;
wire aspage_sel = aspage_on & (A[15:14] == 2'b01);
wire asic_read_driven;
wire [7:0] asic_regs_dout;

assign asic_rd = aspage_sel & mem_rd;
assign asic_dout = (asic_rd && !asic_read_driven) ? memory_bus_byte : asic_regs_dout;

always @(posedge clk) begin
    if (reset) memory_bus_byte <= 8'hFF;
    else if (mem_rd && !(asic_rd && !asic_read_driven)) memory_bus_byte <= cpu_data_bus;
end

wire [159:0] spr_x;
wire [143:0] spr_y;
wire [63:0] spr_mag;
wire [179:0] spr_pal;
wire spr_acc_en;
wire [3:0] spr_acc_idx;
wire spr_wr_en;
wire [11:0] spr_wr_addr;
wire [3:0] spr_wr_data;
wire [3:0] spr_rd_data;
wire spr_attr_wr;

wire [7:0] dma_sar0_lo, dma_sar0_hi, dma_ppr0;
wire [7:0] dma_sar1_lo, dma_sar1_hi, dma_ppr1;
wire [7:0] dma_sar2_lo, dma_sar2_hi, dma_ppr2;
wire dma_sar0_wr, dma_sar1_wr, dma_sar2_wr;
wire dma_ppr0_wr, dma_ppr1_wr, dma_ppr2_wr;
wire [2:0] dma_dcsr_ena;
wire [2:0] dma_dcsr_ena_clr;
wire [2:0] dma_int_set;
wire dma_exec;

asic_regs asic_page(
    .clk(clk),
    .reset(reset),

    .asic_cs(aspage_sel),
    .mem_wr(mem_wr),
    .mem_rd(mem_rd),
    .A(A[13:0]),
    .D_in(D),
    .D_out(asic_regs_dout),
    .read_driven(asic_read_driven),

    .leg_pal_wr(pal_wr),
    .leg_pal_addr(pal_wr_addr),
    .leg_pal_data(pal_wr_data),
    .leg_border(ga_border),
    .leg_inkr(ga_inkr),
    .pal_raddr(pal_raddr),
    .pal_rdata(pal_rdata),

    .pri(reg_pri),
    .splt(reg_splt),
    .sscr(reg_sscr),
    .ssa_hi(reg_ssa_hi),
    .ssa_lo(reg_ssa_lo),

    .intack_raster(last_raster),
    .intack_m1(~M1_n),
    .intack(~M1_n & ~board_iorq_n),
    .int_pending(~ga_int_n),
    .dma_int_set(dma_int_set),
    .dma_exec(dma_exec),
    .vec_byte(vec_byte),
    .vec_valid(vec_valid),

    .sprq_req(1'b0),
    .sprq_addr('0),
    .spr_acc_en(spr_acc_en),
    .spr_acc_idx(spr_acc_idx),
    .spr_wr_en(spr_wr_en),
    .spr_wr_addr(spr_wr_addr),
    .spr_wr_data(spr_wr_data),
    .spr_rd_data(spr_rd_data),
    .spr_attr_wr(spr_attr_wr),
    .spr_x_view(spr_x),
    .spr_y_view(spr_y),
    .spr_mag_view(spr_mag),
    .spr_pal_view(spr_pal),

    .sar0_lo(dma_sar0_lo),
    .sar0_hi(dma_sar0_hi),
    .ppr0(dma_ppr0),
    .sar0_wr(dma_sar0_wr),
    .sar1_lo(dma_sar1_lo),
    .sar1_hi(dma_sar1_hi),
    .ppr1(dma_ppr1),
    .sar1_wr(dma_sar1_wr),
    .sar2_lo(dma_sar2_lo),
    .sar2_hi(dma_sar2_hi),
    .ppr2(dma_ppr2),
    .sar2_wr(dma_sar2_wr),
    .ppr0_wr(dma_ppr0_wr),
    .ppr1_wr(dma_ppr1_wr),
    .ppr2_wr(dma_ppr2_wr),
    .dcsr_ena_out(dma_dcsr_ena),
    .dcsr_ena_clr(dma_dcsr_ena_clr),
    .dma_int_req(dma_int_req),

    .snap_spr_rd(1'b0),
    .snap_spr_addr('0),
    .sna_wr(1'b0),
    .sna_addr('0),
    .sna_data('0),
    .sna_pal_load(1'b0),
    .sna_pal_plain(1'b0),
    .sna_pal_hdr('0)
);

reg spr_attr_wr_last;
always @(posedge clk) spr_attr_wr_last <= spr_attr_wr;

sprites_tdm sprites(
    .clk(clk),
    .reset(reset),
    .pixen(ce_dot),
    .clken(cclk_en_n),
    .hwrap(hwrap),

    .line(crtc_vc),
    .row(crtc_rc),

    .spr_x(spr_x),
    .spr_y(spr_y),
    .spr_mag(spr_mag),
    .attr_wr(spr_attr_wr & ~spr_attr_wr_last),
    .spr_pal(spr_pal),

    .acc_en(spr_acc_en),
    .acc_idx(spr_acc_idx),
    .host_wr(spr_wr_en),
    .host_addr(spr_wr_addr),
    .host_wdata(spr_wr_data),
    .host_rdata(spr_rd_data),

    .spr_en(spr_en),
    .spr_rgb(spr_rgb)
);

/////////////////  PPI, PSG AND DMA SOUND  ////////

wire [7:0] ppi_dout;
wire [7:0] portAin;
wire [7:0] portAout;
wire [7:0] portC;

// Three-channel DMA sound engine.
wire dma_load_owner;
wire cpu_ppi_access = ~A[11] & (io_rd | io_wr);
wire cpu_ppi_write = cpu_ppi_access & io_wr;
// A CPU PPI cycle accepted before the DMA takes ownership must finish. It
// must not be gated low and replayed. Accesses that begin while the DMA owns
// the PPI/PSG wait.
reg cpu_ppi_started;
reg cpu_ppi_stolen;
reg [7:0] cpu_ppi_read_latch;
always @(posedge clk) begin
    if (reset) begin
        cpu_ppi_started <= 1'b0;
        cpu_ppi_stolen <= 1'b0;
        cpu_ppi_read_latch <= 8'hFF;
    end
    else begin
        if (~cpu_ppi_access) begin
            cpu_ppi_started <= 1'b0;
            cpu_ppi_stolen <= 1'b0;
        end
        else begin
            if (~dma_load_owner) cpu_ppi_started <= 1'b1;
            if (cpu_ppi_started & dma_load_owner) cpu_ppi_stolen <= 1'b1;
        end
        if (cpu_ppi_access & io_rd & ~dma_load_owner & ~cpu_ppi_started)
            cpu_ppi_read_latch <= ppi_dout;
    end
end
// A read accepted before the DMA takes ownership keeps its sampled byte,
// although the DMA may replace the live AY bus before the T80 samples on
// PHI_EN_N. An uncontended read stays live until then, notably for VSYNC and
// tape on port B.
assign ppi_cpu_dout = (cpu_ppi_started & io_rd &
    (cpu_ppi_stolen | dma_load_owner)) ?
    cpu_ppi_read_latch : ppi_dout;
// Classify the PPI operation, not only the usual F6xx write of the whole of
// port C. A port A write while BDIR/BC1 already select PSG data, or a bit
// set/reset that enters that state, also writes a PSG register.
wire cpu_bsr_pc7 = cpu_ppi_write & (A[9:8] == 2'b11) & ~D[7] &
    (D[3:1] == 3'd7);
wire cpu_bsr_pc6 = cpu_ppi_write & (A[9:8] == 2'b11) & ~D[7] &
    (D[3:1] == 3'd6);
wire [1:0] cpu_pc76_after = (A[9:8] == 2'b10) ? D[7:6] :
    {cpu_bsr_pc7 ? D[0] : portC[7], cpu_bsr_pc6 ? D[0] : portC[6]};
wire cpu_psg_write = cpu_ppi_write & (cpu_pc76_after == 2'b10) &
    ((A[9:8] == 2'b00) | (A[9:8] == 2'b10) |
     cpu_bsr_pc7 | cpu_bsr_pc6);

wire [15:0] dma_ram_addr;
wire dma_ram_req;
reg dma_ram_ready;
reg [15:0] dma_ram_data;
reg [15:0] dma_ram_word_addr;
wire psg_dma_bdir;
wire psg_dma_bc1;
wire [7:0] psg_dma_dout;
wire psg_dma_active;

wire plus_cclk_en_p = cclk_en_p;
wire plus_crtc_hs = crtc_hs;

asic_dma dma_sound
(
    .clk(clk),
    .reset(reset),
    .cclk_en_p(plus_cclk_en_p),
    .hsync(plus_crtc_hs),

    .sna_load('0),
    .sna_loop_cnt0('0),
    .sna_loop_cnt1('0),
    .sna_loop_cnt2('0),
    .sna_loop_addr0('0),
    .sna_loop_addr1('0),
    .sna_loop_addr2('0),
    .sna_pause_cnt0('0),
    .sna_pause_cnt1('0),
    .sna_pause_cnt2('0),
    .sna_pause_presc0('0),
    .sna_pause_presc1('0),
    .sna_pause_presc2('0),
    .sna_hsync('0),

    .sar0_lo(dma_sar0_lo),
    .sar0_hi(dma_sar0_hi),
    .ppr0(dma_ppr0),
    .sar0_wr(dma_sar0_wr),
    .ppr0_wr(dma_ppr0_wr),

    .sar1_lo(dma_sar1_lo),
    .sar1_hi(dma_sar1_hi),
    .ppr1(dma_ppr1),
    .sar1_wr(dma_sar1_wr),
    .ppr1_wr(dma_ppr1_wr),

    .sar2_lo(dma_sar2_lo),
    .sar2_hi(dma_sar2_hi),
    .ppr2(dma_ppr2),
    .sar2_wr(dma_sar2_wr),
    .ppr2_wr(dma_ppr2_wr),

    .dcsr_ena(dma_dcsr_ena),
    .dcsr_ena_clr(dma_dcsr_ena_clr),
    .dma_int_set(dma_int_set),
    .dma_exec(dma_exec),

    .sar0_addr(),
    .sar1_addr(),
    .sar2_addr(),
    .snap_dma_idle(),
    .snap_dma_phase(),

    .ram_req(dma_ram_req),
    .ram_addr(dma_ram_addr),
    .ram_data(dma_ram_data),
    .ram_ready(dma_ram_ready),
    .ram_word_addr(dma_ram_word_addr),

    .cpu_psg_addr(cpu_psg_addr),
    .cpu_ppi_access(cpu_ppi_access),
    .cpu_psg_write(cpu_psg_write),
    .dma_load_owner(dma_load_owner),
    .dma_load_busy(),

    .psg_bdir(psg_dma_bdir),
    .psg_bc1(psg_dma_bc1),
    .psg_dout(psg_dma_dout),
    .psg_active(psg_dma_active)
);

assign dma_ppi_wait = dma_load_owner & cpu_ppi_access & ~cpu_ppi_started;

reg [7:0] cpu_psg_addr;
always @(posedge clk) begin
    if (reset) cpu_psg_addr <= 8'd0;
    else if (~psg_dma_active && portC[7] && portC[6]) cpu_psg_addr <= portAout;
end

wire tape_signal;

i8255 PPI(
    .reset(reset),
    .clk_sys(clk),

    .addr(A[9:8]),
    .idata(D),
    .odata(ppi_dout),
    .cs(~A[11]),
    .we(io_wr & ~dma_ppi_wait),
    .oe(io_rd & ~dma_ppi_wait),

    .ipa(portAin),
    .opa(portAout),
    .ipb({has_tape ? tape_in : 1'b1, 2'b11, 4'b1111, crtc_vs}),
    .ipc(8'hFF),
    .opc(portC),

    .plus_mode(1'b1),

    .sna_load(1'b0),
    .sna_opa('0),
    .sna_opb('0),
    .sna_opc('0),
    .sna_control('0)
);

assign tape_motor = has_tape & portC[4];
assign tape_out = has_tape & portC[5];

wire [7:0] ch_a;
wire [7:0] ch_b;
wire [7:0] ch_c;
wire [7:0] kbd_out;

assign audio_l = {1'b0, ch_a[7:1]} + {2'b00, ch_b[7:2]};
assign audio_r = {1'b0, ch_c[7:1]} + {2'b00, ch_b[7:2]};

YM2149 PSG(
    .RESET(reset),
    .CLK(clk),
    .CE(cclk_en_p),
    .SEL(1'b0),
    .MODE(1'b0),

    .BC(psg_dma_active ? psg_dma_bc1 : portC[6]),
    .BDIR(psg_dma_active ? psg_dma_bdir : portC[7]),
    .DI(psg_dma_active ? psg_dma_dout : portAout),
    .DO(portAin),

    .CHANNEL_A(ch_a),
    .CHANNEL_B(ch_b),
    .CHANNEL_C(ch_c),

    .IOA_in(kbd_out),
    .IOB_in(8'hFF),

    .SNA_LOAD(1'b0),
    .SNA_ADDR('0),
    .SNA_REGS('0)
);

hid HID(
    .reset(reset),
    .clk(clk),

    .right_shift_mod(right_shift_mod),
    .keypad_mod(keypad_mod),
    .ps2_key(ps2_key),
    .joystick1(joy1),
    .joystick2(joy2),

    .Y(portC[3:0]),
    .X(kbd_out)
);

/////////////////  VIDEO MEMORY  //////////////////

reg [14:0] vram_addr;
wire [15:0] vram_din;
wire vram_ready;

reg vram_bs;
reg cas_n_old;
reg [7:0] vram_d;
reg [7:0] vram_second_byte = 8'd0;

always @(posedge clk) begin
    if (reset) begin
        dma_ram_ready <= 1'b0;
        dma_ram_data <= 16'd0;
        dma_ram_word_addr <= 16'd0;
        vidword <= 16'd0;
    end
    else begin
        dma_ram_ready <= vram_ready && (vram_addr == dma_ram_addr[15:1]);
        dma_ram_data <= vram_din;
        dma_ram_word_addr <= {dma_ram_addr[15:1], 1'b0};
        if (cclk_en_p) vidword[7:0] <= vram_d;
        if (cclk_en_n) vidword[15:8] <= vram_d;
    end
end

// Two bytes in each microsecond. The second one comes from the word of the first,
// as the SDRAM can read it again in between.
always @(posedge clk) begin
    cas_n_old <= cas_n;
    if (!cpu_n) vram_bs <= 1'b0;
    else begin
        vram_addr <= dma_ram_req ? dma_ram_addr[15:1] :
                     {crtc_ma[13:12], crtc_ra[2:0], crtc_ma[9:0]};
        if (!ras_n && !cas_n_old && cas_n) vram_bs <= 1'b1;
        if (!ras_n && !cas_n) begin
            if (!vram_bs) begin
                vram_d <= vram_din[7:0];
                vram_second_byte <= vram_din[15:8];
            end
            else vram_d <= vram_second_byte;
        end
    end
end

/////////////////  MEMORY MAP  ////////////////////

wire [22:0] ram_a;

Amstrad_MMU MMU(
    .CLK(clk),
    .reset(reset),
    .ram64k(~has_fdc),            // only the 6128+ has 128 KB
    .romen_n(1'b1),               // all the ROM is in the cartridge
    .rom_present(1'b0),
    .A(A),
    .D(D),
    .io_WR(io_wr),
    .ram_A(ram_a),

    .sna_load(1'b0),
    .sna_ram_config('0),
    .sna_rom_select('0)
);

wire cpu_cart_valid;
wire [4:0] cpu_cart_page;
wire [13:0] cpu_cart_offset;
wire cpu_cart_ready;
wire cpu_cart_granted;
wire [7:0] cpu_cart_data;

plus_mmu plus_mmu(
    .clk(clk),
    .reset(reset),
    .plus_mode(1'b1),
    .gx4000(gx4000),
    .io_rd(io_rd),
    .io_wr(io_wr),
    .mem_rd(mem_rd),
    .A(A),
    .D(io_rd ? io_bus_byte : D),
    .exp_n(1'b0),
    .board_present(1'b0),

    .cart_valid(cpu_cart_valid),
    .cart_page(cpu_cart_page),
    .cart_offset(cpu_cart_offset),
    .cart_ready(cpu_cart_ready),
    .cart_granted(cpu_cart_granted),
    .cart_data(cpu_cart_data),
    .cart_busy(cart_busy),

    .cart_own(cart_own),
    .cart_stall(cart_stall),
    .cart_dout(cart_dout),

    .asic_page_on(aspage_on),
    .asic_unlocked(asic_unlocked),

    .sna_load(1'b0),
    .sna_rmr2('0),
    .sna_unlock('0),
    .sna_ga_config('0),
    .sna_romsel('0),
    .sna_seq_state('0)
);

/////////////////  CARTRIDGE  /////////////////////

wire parser_wait;
wire load_begin;
wire load_commit;
wire load_abort;
wire load_valid;
wire [4:0] load_page;
wire [13:0] load_offset;
wire [7:0] load_data;
wire load_ready;

plus_cpr_parser parser(
    .clk(clk),
    .reset(loader_reset),
    .cpr_download(cart_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr({2'b00, ioctl_addr}),
    .ioctl_dout(ioctl_dout),
    .ioctl_wait(parser_wait),
    .load_begin(load_begin),
    .load_commit(load_commit),
    .load_abort(load_abort),
    .load_valid(load_valid),
    .load_page(load_page),
    .load_offset(load_offset),
    .load_data(load_data),
    .load_ready(load_ready)
);

wire cart_req;
wire cart_wr;
wire [1:0] cart_bank;
wire [22:0] cart_addr;
wire [7:0] cart_din;
wire [7:0] cart_rdata;
wire cart_ack;
wire cart_grant;

// The io controller does not wait while 512 KB are cleared
plus_cartridge_memory #(
    .CLEAR_BYTES(20'd1))
cartridge(
    .clk(clk),
    .cold_reset(loader_reset),
    .detach(1'b0),

    .load_begin(load_begin),
    .load_preserve(1'b0),
    .load_group_count('0),
    .load_group_numbers('0),
    .load_group_masks('0),
    .load_commit(load_commit),
    .load_abort(load_abort),
    .load_valid(load_valid),
    .load_page(load_page),
    .load_offset(load_offset),
    .load_data(load_data),
    .load_ready(load_ready),

    .cpu_valid(cpu_cart_valid),
    .cpu_page(cpu_cart_page),
    .cpu_offset(cpu_cart_offset),
    .cpu_ready(cpu_cart_ready),
    .cpu_data(cpu_cart_data),
    .cpu_granted(cpu_cart_granted),

    .image_valid(cart_valid),
    .busy(cart_busy),

    .mem_req(cart_req),
    .mem_write(cart_wr),
    .mem_bank(cart_bank),
    .mem_addr(cart_addr),
    .mem_wdata(cart_din),
    .mem_ack(cart_ack),
    .mem_grant(cart_grant),
    .mem_rdata(cart_rdata)
);

/////////////////  TAPE  //////////////////////////

reg [22:0] tape_play_addr;
reg [22:0] tape_size;
reg tape_wr;
reg tape_reset;
reg tape_ack_last;
wire tape_req;
wire tape_ack;
wire tape_wr_ack;
wire [7:0] tape_dout;

always @(posedge clk) begin
    tape_ack_last <= tape_ack;
    tape_reset <= tape_download | reset_in;

    if (tape_wr_ack) tape_wr <= 1'b0;
    if (tape_download && ioctl_wr) begin
        tape_wr <= 1'b1;
        tape_size <= ioctl_addr[22:0] + 23'd1;
    end

    if (loader_reset) begin
        tape_wr <= 1'b0;
        tape_size <= 23'd0;
        tape_reset <= 1'b1;
    end

    if (tape_reset) tape_play_addr <= 23'd0;
    else if ((tape_ack ^ tape_ack_last) && tape_play_addr < tape_size) tape_play_addr <= tape_play_addr + 23'd1;
end

tzxplayer #(
    .NORMAL_PILOT_LEN(2000),
    .NORMAL_SYNC1_LEN(855),
    .NORMAL_SYNC2_LEN(855),
    .NORMAL_ZERO_LEN(855),
    .NORMAL_ONE_LEN(1710),
    .HEADER_PILOT_PULSES(4095),
    .NORMAL_PILOT_PULSES(4095))
tzxplayer(
    .clk(clk),
    .ce(1'b1),
    .restart_tape(tape_reset),
    .host_tap_in(tape_dout),
    .tzx_req(tape_req),
    .tzx_ack(tape_ack),
    .cass_read(tape_cdt),
    .cass_motor(tape_motor)
);

assign ioctl_busy = parser_wait | tape_wr | ~sdram_ready;

/////////////////  FLOPPY  ////////////////////////

wire fdc_motor_sel;
wire fdc_sel;
wire [7:0] u765_dout;
reg motor = 1'b0;
reg fdc_wr_last;
reg ce_u765;
reg [1:0] disk_ready = 2'b00;

assign fdc_motor = motor;
assign fdc_dout = (fdc_sel & io_rd) ? u765_dout : 8'hFF;

plus_fdc_decode fdc_decode(
    .addr(A),
    .plus_mode(1'b1),
    .plus_has_fdc(has_fdc),
    .fdc_disabled(1'b0),
    .motor_sel(fdc_motor_sel),
    .u765_sel(fdc_sel)
);

always @(posedge clk) begin
    ce_u765 <= (div == 3'd0);
    fdc_wr_last <= io_wr;
    if (reset) motor <= 1'b0;
    else if (~fdc_wr_last && io_wr && fdc_motor_sel) motor <= D[0];
    if (img_mounted[0]) disk_ready[0] <= |img_size;
    if (img_mounted[1]) disk_ready[1] <= |img_size;
end

u765 u765(
    .clk_sys(clk),
    .ce(ce_u765),
    .reset(reset),
    .fast(fdc_fast),

    .a0(A[0] | io_wr),            // both write addresses are the data register
    .ready(disk_ready),
    .motor({motor, motor}),
    .available(2'b11),
    .nRD(~(fdc_sel & io_rd)),
    .nWR(~(fdc_sel & io_wr)),
    .din(D),
    .dout(u765_dout),

    .img_mounted(img_mounted),
    .img_size(img_size),
    .img_wp(1'b0),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr)
);

/////////////////  SDRAM  /////////////////////////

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

    .init(init),
    .ready(sdram_ready),
    .clk(clk),
    .clkref(ce_ref),

    .bank(2'd0),
    .din(D),
    .dout(ram_dout),
    .addr(ram_a),
    .oe(~reset & mem_rd & ~cart_own & ~aspage_sel),
    .we(~reset & mem_wr & ~aspage_sel),

    .cart_req(cart_req),
    .cart_wr(cart_wr),
    .cart_bank(cart_bank),
    .cart_addr(cart_addr),
    .cart_din(cart_din),
    .cart_dout(cart_rdata),
    .cart_ack(cart_ack),
    .cart_grant(cart_grant),

    .vram_bank(2'd0),
    .vram_addr({7'b0000010, vram_addr, 1'b0}),
    .vram_dout(vram_din),
    .vram_ready(vram_ready),

    .tape_addr(tape_download ? ioctl_addr[22:0] : tape_play_addr),
    .tape_din(ioctl_dout),
    .tape_dout(tape_dout),
    .tape_wr(tape_wr),
    .tape_wr_ack(tape_wr_ack),
    .tape_rd(~tape_download & (tape_req ^ tape_ack)),
    .tape_rd_ack(tape_ack)
);

endmodule
