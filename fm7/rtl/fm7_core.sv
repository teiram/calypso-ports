// FM-7 / FM-8 machine: both 6809s, the I/O and the raster. Main RAM, BASIC ROM and video
// RAM are outside, behind request/acknowledge ports. Reduced from the MiSTer core.v: no
// FM77AV, and everything runs on clk with enables.

module fm7_core(
    input clk,
    input resetn,
    input fm8,
    input [1:0] bootrom_sel,

    // memory: req toggles with a stable request, done when ack == req
    output reg main_req = 1'b0,
    input main_ack,
    output reg main_we,
    output reg main_rom,
    output reg [15:0] main_addr,
    output reg [7:0] main_din,
    input [7:0] main_dout,

    output reg sub_req = 1'b0,
    input sub_ack,
    output reg sub_we,
    output reg [1:0] sub_plane,
    output reg [13:0] sub_addr,
    output reg [7:0] sub_din,
    input [7:0] sub_dout,

    output fetch_req,
    output [13:0] fetch_addr,
    input [23:0] fetch_data,

    output [16:0] kanji_addr,
    output kanji_rd,
    input kanji_gnt,
    input kanji_ready,
    input [15:0] kanji_data,

    // boot ROM, character generator and sub monitor
    input ld_m152_wr,
    input ld_m153_wr,
    input ld_m154_wr,
    input [14:0] ld_addr,
    input [7:0] ld_data,

    output ce_pix,
    output [2:0] grb,
    output hsync_n,
    output vsync_n,
    output hblank,
    output vblank,

    input [10:0] ps2_key,
    input [5:0] joystick_0,
    input [5:0] joystick_1,
    input [11:0] joykey_pad,
    input joykey_en,

    output [9:0] psg_snd,
    output buzzer,

    input cin,
    output motor,
    input tape_turbo,
    output turbo_on,
    output tape_tick,

    input [1:0] img_mounted,
    input img_readonly,
    input [63:0] img_size,
    input [2:0] disk_index [2],
    output [31:0] sd_lba [2],
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input [1:0] sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din [2],
    input sd_buff_wr
);

    /////////////////  MAIN CPU  ////////////////////////

    wire main_cen;
    wire sub_cen;
    wire timer_cen;
    wire main_held;
    wire main_hold;
    wire main_addr_stb;
    wire main_write_stb;
    wire [15:0] ma;
    wire [7:0] mdo;
    wire [7:0] mdi;
    wire main_rnw;
    wire EB;
    wire QB;
    wire main_ba;
    wire main_bs;
    wire GHn;
    wire IRQn;
    wire FIRQn;

    mc6809s main_cpu(
        .clk(clk),
        .cen(main_cen),
        .hold(main_hold),
        .D(mdi),
        .DOut(mdo),
        .ADDR(ma),
        .RnW(main_rnw),
        .BS(main_bs),
        .BA(main_ba),
        // the FM-8 has no interrupt source on the main side
        .nIRQ(IRQn | fm8),
        .nFIRQ(FIRQn),
        .nNMI(1'b1),
        .nRESET(resetn),
        .nHALT(GHn),
        .nDMABREQ(1'b1),
        .E(EB),
        .Q(QB),
        .addr_stb(main_addr_stb),
        .write_stb(main_write_stb),
        .owed(main_held),
        .RegData()
    );

    // strobes only while E is high: the address is settled
    wire RDQEn = ~(main_rnw & EB);
    wire WTQEn = main_rnw | ~(QB & EB);

    /////////////////  MAIN DECODE  ////////////////////////

    wire IOSn;
    wire FD0Xn;
    wire PLTREGn;
    wire AB3n;
    wire WFD00n;
    wire WFD01n;
    wire WFD02n;
    wire WFD03n;
    wire WFD05n;
    wire WFD37n;
    wire WFD0Dn;
    wire WFD0En;
    wire WFD0Fn;
    wire RFD00n;
    wire RFD01n;
    wire RFD02n;
    wire RFD03n;
    wire RFD04n;
    wire RFD05n;
    wire RFD0En;
    wire RFD0Fn;
    wire WFD20n;
    wire WFD21n;
    wire RFD22n;
    wire RFD23n;

    MDECODE MDECODE(
        .MADDRBUS(ma),
        .RDEn(RDQEn),
        .E(EB),
        .RWBn(~main_rnw),
        .WTQEn(WTQEn),
        .IOSn(IOSn),
        .FD0Xn(FD0Xn),
        .PLTREGn(PLTREGn),
        .AB3n(AB3n),
        .WFD00n(WFD00n),
        .WFD01n(WFD01n),
        .WFD02n(WFD02n),
        .WFD03n(WFD03n),
        .WFD05n(WFD05n),
        .WFD37n(WFD37n),
        .WFD0Dn(WFD0Dn),
        .WFD0En(WFD0En),
        .WFD0Fn(WFD0Fn),
        .RFD00n(RFD00n),
        .RFD01n(RFD01n),
        .RFD02n(RFD02n),
        .RFD03n(RFD03n),
        .RFD04n(RFD04n),
        .RFD05n(RFD05n),
        .RFD0En(RFD0En),
        .RFD0Fn(RFD0Fn),
        .WFD20n(WFD20n),
        .WFD21n(WFD21n),
        .RFD22n(RFD22n),
        .RFD23n(RFD23n)
    );

    // $fc00-$ffff: shared RAM, I/O, boot ROM, RAM
    wire FCXXn = ~&ma[15:10];
    wire [3:0] m139_q;
    m139 m139(
        .clk(clk),
        .addr(ma[9:1]),
        .q(m139_q),
        .cs_n(FCXXn),
        .rdy_n()
    );
    wire SUBSELn = FCXXn | m139_q[0];
    wire BTROMn = FCXXn | m139_q[2];
    wire RAM1HB1n = FCXXn | m139_q[3];

    // $fd0f: a read maps the BASIC ROM at $8000-$fbff, a write maps the RAM
    reg basic_on;
    always @(posedge clk)
        if (!resetn)
            basic_on <= bootrom_sel == 2'd0;
        else if (~RFD0Fn)
            basic_on <= 1'b1;
        else if (~WFD0Fn)
            basic_on <= 1'b0;

    wire [7:0] boot_q;
    rom_ram #(
        .AW(11))
    m152(
        .clk(clk),
        .addr({bootrom_sel, ma[8:0]}),
        .q(boot_q),
        .we(ld_m152_wr),
        .waddr(ld_addr[10:0]),
        .wdata(ld_data)
    );

    /////////////////  MAIN MEMORY  ////////////////////////

    reg main_ack_s;
    wire main_mem = FCXXn | ~RAM1HB1n;
    assign main_hold = main_req ^ main_ack_s;

    always @(posedge clk) begin
        main_ack_s <= main_ack;
        if (main_mem && ((main_addr_stb && main_rnw) || main_write_stb)) begin
            main_req <= ~main_req;
            main_we <= ~main_rnw;
            // writes always go to the RAM, under the ROM too
            main_rom <= main_rnw & ma[15] & FCXXn & basic_on;
            main_addr <= ma;
            main_din <= mdo;
        end
    end

    /////////////////  MAIN I/O  ////////////////////////

    wire [7:0] clk_dout;
    wire [7:0] timer_dout;
    wire [7:0] periph_dout;
    wire [7:0] mfd_dout;
    wire [7:0] key_mdout;
    wire [7:0] key_sdout;
    wire [7:0] psg_dout;
    wire [7:0] kanji_dout;
    wire [7:0] pal_dout;
    wire [7:0] shared_dout;
    wire FD1Fn;
    wire FD_CSn;
    wire SHALTn;
    wire SHALTACn;

    assign mdi =
        // the FM-8 keyboard is wired to the sub CPU only, no sound, no palette
        fm8 & ~RFD00n ? 8'hfe :
        fm8 & ~RFD01n ? 8'hff :
        fm8 & ~RFD03n ? 8'hff :
        fm8 & ~RFD04n ? timer_dout & 8'hfb :
        fm8 & ~RFD0En ? 8'hff :
        fm8 & ~PLTREGn ? 8'hff :
        ~(RFD00n & RFD01n) ? key_mdout :
        ~RFD02n ? periph_dout :
        ~RFD03n ? clk_dout :
        ~(RFD04n & RFD05n) ? timer_dout :
        ~RFD0En ? psg_dout :
        ~(IOSn | (FD1Fn & FD_CSn)) ? mfd_dout :
        ~(RFD22n & RFD23n) ? kanji_dout :
        ~PLTREGn ? pal_dout :
        ~IOSn ? 8'hff :
        // the shared RAM answers only while the sub CPU is halted
        ~SUBSELn ? (SHALTn ? 8'hff : shared_dout) :
        ~BTROMn ? boot_q : main_dout;

    wire KEYINn;
    wire LPINTn;
    wire LPMASKn;
    wire TMMASK;
    wire IRQCLRn;
    clocks clocks(
        .clk(clk),
        .resetn(resetn),
        .fm8(fm8),

        .turbo(tape_turbo),
        .turbo_on(turbo_on),
        .main_held(main_held),
        .main_cen(main_cen),
        .sub_cen(sub_cen),
        .tape_tick(tape_tick),
        .timer_cen(timer_cen),

        .IRQCLRn(IRQCLRn),
        .RFD03n(RFD03n),
        .KEYINn(KEYINn),
        .LPINTn(LPINTn),
        .TMMASK(TMMASK),
        .dout(clk_dout),
        .IRQn(IRQn)
    );

    wire BUZZERn;
    wire ATTENTn;
    wire BUSY;
    wire BREAKn;
    wire sub_nmi_n;
    TIMER TIMER(
        .CLKSYS(clk),
        .MDATABUS_in(mdo),
        .MDATABUS_out(timer_dout),
        .WFD03n(WFD03n),
        .BUZZERn(BUZZERn),
        .RESETBn(resetn),
        .EB(EB),
        .Z80W(1'b0),
        .REFGRVTn(1'b1),
        .ATTENTn(ATTENTn),
        .RFD04n(RFD04n),
        .RFD05n(RFD05n),
        .BUSY(BUSY),
        .SHALTACn(SHALTACn),
        .BREAKn(BREAKn),
        .EXTDETn(1'b0),
        .CLK0_3_CEN(timer_cen),
        .SOUND(buzzer),
        .SCLKNMIn(sub_nmi_n),
        .DMAn(),
        .FIRQn(FIRQn)
    );

    wire CANCELn;
    wire SUBHALTREQn;
    PERIPHERAL PERIPHERAL(
        .CLKSYS(clk),
        .MDATABUS_in(mdo),
        .MDATABUS_out(periph_dout),
        .WFD00n(WFD00n),
        .WFD01n(WFD01n),
        .WFD05n(WFD05n),
        .RFD02n(RFD02n),
        .RFD03n(RFD03n),
        .RESETBn(resetn),
        .LPMASKn(LPMASKn),
        .LPINTn(LPINTn),
        .IRQCLRn(IRQCLRn),
        .LPBUSY(),
        .GHn(GHn),
        .Z80W(),
        .CANCELn(CANCELn),
        .SUBHALTREQn(SUBHALTREQn),
        .motor(motor),
        .cin(cin)
    );

    KANJI KANJI(
        .CLKSYS(clk),
        .RESETBn(resetn),
        .MDATABUS_in(mdo),
        .WFD20n(WFD20n),
        .WFD21n(WFD21n),
        .RFD22n(RFD22n),
        .RFD23n(RFD23n),
        .MDATABUS_out(kanji_dout),
        .KANJI_ADDR(kanji_addr),
        .KANJI_RD(kanji_rd),
        .KANJI_GNT(kanji_gnt),
        .KANJI_READY(kanji_ready),
        .KANJI_DATA(kanji_data)
    );

    psg psg(
        .clk(clk),
        .resetn(resetn),
        .WFD0Dn(WFD0Dn | fm8),
        .WFD0En(WFD0En | fm8),
        .din(mdo),
        .dout(psg_dout),
        .joystick_0(joystick_0),
        .joystick_1(joystick_1),
        .snd(psg_snd)
    );

    /////////////////  SUB CPU  ////////////////////////

    wire [15:0] sa;
    wire [7:0] sdo;
    wire [7:0] sdi;
    wire sub_rnw;
    wire SEB;
    wire SQB;
    wire sub_ba;
    wire sub_bs;
    wire sub_hold;
    wire sub_addr_stb;
    wire sub_write_stb;
    wire SUBIRQn;
    wire KSTROBEn;

    mc6809s sub_cpu(
        .clk(clk),
        .cen(sub_cen),
        .hold(sub_hold),
        .D(sdi),
        .DOut(sdo),
        .ADDR(sa),
        .RnW(sub_rnw),
        .BS(sub_bs),
        .BA(sub_ba),
        .nIRQ(SUBIRQn),
        .nFIRQ(KSTROBEn),
        .nNMI(sub_nmi_n),
        .nRESET(resetn),
        .nHALT(SHALTn),
        .nDMABREQ(1'b1),
        .E(SEB),
        .Q(SQB),
        .addr_stb(sub_addr_stb),
        .write_stb(sub_write_stb),
        .owed(),
        .RegData()
    );

    wire SRDQEn = ~(sub_rnw & SEB);
    wire SQANDEn = ~(SQB & SEB);
    wire SWTQEn = SQANDEn | sub_rnw;

    wire VPAGE1n;
    wire VPAGE2n;
    wire VPAGE3n;
    wire SROMSELn;
    wire SRAM1CSn;
    wire SRAM2CSn;
    wire SROMDn;
    wire SSMEMn;
    wire SCRTSWn;
    wire SVRACSn;
    wire SBUSYSETn;
    wire SLEDn;
    wire SREGHn;
    wire SREGLn;
    wire KDATAn;
    wire KACKNGn;
    wire SIRQCLRn;
    wire SDRAMGn;
    wire SDRAMRn;
    wire SDRAMBn;

    SDECODE SDECODE(
        .SADDRBUS(sa),
        .machine_av(1'b0),
        .SQB(SQB),
        .SEB(SEB),
        .SBA(sub_ba),
        .SQANDEn(SQANDEn),
        .SRWB(sub_rnw),
        .VPAGE1n(VPAGE1n),
        .VPAGE2n(VPAGE2n),
        .VPAGE3n(VPAGE3n),
        .SCPUWEn(),
        .SRDEn(),
        .SROMSELn(SROMSELn),
        .SRAM1CSn(SRAM1CSn),
        .SRAM2CSn(SRAM2CSn),
        .SROMDn(SROMDn),
        .SSMEMn(SSMEMn),
        .SCRTSWn(SCRTSWn),
        .SVRACSn(SVRACSn),
        .SBUSYSETn(SBUSYSETn),
        .SLEDn(SLEDn),
        .SREGHn(SREGHn),
        .SREGLn(SREGLn),
        .KDATAn(KDATAn),
        .KACKNGn(KACKNGn),
        .SIRQCLRn(SIRQCLRn),
        .BUZZERn(BUZZERn),
        .ATTENTn(ATTENTn),
        .SDRAMGn(SDRAMGn),
        .SDRAMRn(SDRAMRn),
        .SDRAMBn(SDRAMBn),
        .SDRAMV1n(),
        .SDRAMV2n(),
        .SDRAMV3n()
    );

    wire SVDHALT;
    wire SVDOFFn;
    wire DPAGE1;
    wire DPAGE2;
    wire DPAGE3;
    FLAGS FLAGS(
        .CLKSYS(clk),
        .SEB(SEB),
        .SRWB(sub_rnw),
        .SCRTSWn(SCRTSWn),
        .SRESETn(resetn),
        .SLEDn(SLEDn),
        .CANCELn(CANCELn),
        .SIRQCLRn(SIRQCLRn),
        .MDATABUS_in(mdo),
        .RESETBn(resetn),
        // no multipage register on the FM-8
        .WFD37n(WFD37n | fm8),
        .SRWBn(~sub_rnw),
        .SVDHALT(SVDHALT),
        .SVRACSn(SVRACSn),
        .SUBHALTREQn(SUBHALTREQn),
        .SBUSYSETn(SBUSYSETn),
        .SHALTSTn(~(sub_ba & sub_bs)),
        .SHALTn(SHALTn),
        .SVDOFFn(SVDOFFn),
        .SUBIRQn(SUBIRQn),
        .BUSY(BUSY),
        .SHALTACn(SHALTACn),
        .VPAGE1n(VPAGE1n),
        .VPAGE2n(VPAGE2n),
        .VPAGE3n(VPAGE3n),
        .DPAGE1(DPAGE1),
        .DPAGE2(DPAGE2),
        .DPAGE3(DPAGE3),
        .INS()
    );

    /////////////////  SUB MEMORY  ////////////////////////

    wire [7:0] m141_q;
    wire [7:0] m123_q;
    wire [7:0] font_q;
    wire [7:0] monitor_q;

    ram #(
        .addr_width(11),
        .data_width(8))
    m141(
        .clk(clk),
        .addr(sa[10:0]),
        .din(sdo),
        .q(m141_q),
        .rd_n(1'b0),
        .wr_n(SWTQEn),
        .ce_n(SRAM1CSn)
    );

    ram #(
        .addr_width(11),
        .data_width(8))
    m123(
        .clk(clk),
        .addr(sa[10:0]),
        .din(sdo),
        .q(m123_q),
        .rd_n(1'b0),
        .wr_n(SWTQEn),
        .ce_n(SRAM2CSn)
    );

    rom_ram #(
        .AW(11))
    m153(
        .clk(clk),
        .addr(sa[10:0]),
        .q(font_q),
        .we(ld_m153_wr),
        .waddr(ld_addr[10:0]),
        .wdata(ld_data)
    );

    rom_ram #(
        .AW(13))
    m154(
        .clk(clk),
        .addr(sa[12:0]),
        .q(monitor_q),
        .we(ld_m154_wr),
        .waddr(ld_addr[12:0]),
        .wdata(ld_data)
    );

    SRAM SRAM(
        .CLKSYS(clk),
        .SADDRBUS(sa),
        .MADDRBUS(ma),
        .SDATA_in(sdo),
        .MDATA_in(mdo),
        .SRDATA_out(shared_dout),
        .SHALTACn(SHALTACn),
        .RDQEn(RDQEn),
        .SRDQEn(SRDQEn),
        .WTQEn(WTQEn),
        .SWTQEn(SWTQEn),
        .SSMEMn(SSMEMn),
        .SUBSELn(SUBSELn),
        .AV_SHARED_SEL(1'b0),
        .AV_SHARED_ADDR(10'd0),
        .AV_SHARED_WRITE(1'b0),
        .AV_SHARED_DIN(8'd0),
        .AV_SHARED_DOUT(),
        .AV_SUBRAM_SEL(1'b0)
    );

    // ---- video RAM ----
    wire [13:0] vram_addr;
    wire raster_slot;
    wire sub_vram = ~(SDRAMBn & SDRAMRn & SDRAMGn);
    wire [1:0] plane = ~SDRAMBn ? 2'd0 : ~SDRAMRn ? 2'd1 : 2'd2;
    wire plane_masked = ~SDRAMBn ? VPAGE1n : ~SDRAMRn ? VPAGE2n : VPAGE3n;
    reg sub_ack_s;
    assign sub_hold = (sub_req ^ sub_ack_s) | (sub_vram & raster_slot);

    always @(posedge clk) begin
        sub_ack_s <= sub_ack;
        if (sub_vram && ((sub_addr_stb && sub_rnw) || (sub_write_stb && ~plane_masked))) begin
            sub_req <= ~sub_req;
            sub_we <= ~sub_rnw;
            sub_plane <= plane;
            sub_addr <= vram_addr;
            sub_din <= sdo;
        end
    end

    assign sdi =
        ~(KDATAn & KACKNGn) ? key_sdout :
        sub_vram ? (plane_masked ? 8'hff : sub_dout) :
        ~SSMEMn ? shared_dout :
        ~SRAM1CSn ? m141_q :
        ~SRAM2CSn ? m123_q :
        ~SROMDn ? font_q :
        ~SROMSELn ? monitor_q : 8'hff;

    /////////////////  VIDEO  ////////////////////////

    fm7_video video(
        .clk(clk),
        .resetn(resetn),
        .ce_pix(ce_pix),

        .saddr(sa),
        .sdata(sdo),
        .SREGLn(SREGLn),
        .SREGHn(SREGHn),
        .vram_addr(vram_addr),
        .raster_slot(raster_slot),
        .SVDHALT(SVDHALT),

        .fetch_req(fetch_req),
        .fetch_addr(fetch_addr),
        .fetch_data(fetch_data),

        .SVDOFFn(SVDOFFn),
        .plane_off({DPAGE3, DPAGE2, DPAGE1}),
        .maddr(ma),
        .mdata(mdo),
        // fixed colours on the FM-8
        .PLTREGn(PLTREGn | fm8),
        .WTQEn(WTQEn),
        .pal_dout(pal_dout),

        .grb(grb),
        .hsync_n(hsync_n),
        .vsync_n(vsync_n),
        .hblank(hblank),
        .vblank(vblank)
    );

    /////////////////  KEYBOARD  ////////////////////////

    wire [10:0] key_event;
    JOYKEYS JOYKEYS(
        .CLK(clk),
        .RESETn(resetn),
        .ENABLE(joykey_en),
        .SCAN_MODE(1'b0),
        .JOY(joykey_pad),
        .PS2_IN(ps2_key),
        .PS2_OUT(key_event)
    );

    KEYBOARD KEYBOARD(
        .CLKSYS(clk),
        .RESETBn(resetn),
        .ps2_key(key_event),
        .MDATA_in(mdo),
        .SKDATA(key_sdout),
        .MKDATA(key_mdout),
        .KDATAn(KDATAn),
        .KACKNGn(KACKNGn),
        .RFD00n(RFD00n),
        .RFD01n(RFD01n),
        .EB(EB),
        .SEB(SEB),
        .SCLK2(1'b0),
        .WFD02n(WFD02n),
        .KSTROBEn(KSTROBEn),
        .BREAKn(BREAKn),
        .fm8_switch(~fm8),
        .LPMASKn(LPMASKn),
        .TMMASK(TMMASK),
        .KEYINn(KEYINn),
        .RPT_MODE_STB(1'b0),
        .RPT_MODE_ON(1'b0),
        .RPT_TIME_STB(1'b0),
        .RPT_DELAY(8'd0),
        .RPT_INTERVAL(8'd0),
        .KEY_CODING(2'd0),
        .LED_STB(1'b0),
        .LED_VAL(2'd0),
        .CAPS(),
        .KANA()
    );

    /////////////////  FLOPPY  ////////////////////////

    wire EIRQn;
    wire [7:0] fd_wdata;
    wire [7:0] fd_rdata;
    wire [2:0] fd_rs;
    wire fd_drq_n;
    wire fd_intrq_n;
    wire fd_mr_n;
    wire fd_we_n;
    wire fd_re_n;

    MFD MFD(
        .CLKSYS(clk),
        .MADDRBUS(ma),
        .MDATABUS_out(mdo),
        .MFD_out(mfd_dout),
        .IOSn(IOSn),
        .EB(EB),
        .QB(QB),
        .RESETBn(resetn),
        .RWB(main_rnw),
        .EIRQn(EIRQn),
        .FD1Fn(FD1Fn),
        .FD_CSn(FD_CSn),
        .FD_Dout(fd_wdata),
        .FD_Din(fd_rdata),
        .FD_RS(fd_rs),
        .FD_DRQn(fd_drq_n),
        .FD_INTRQn(fd_intrq_n),
        .FD_MRn(fd_mr_n),
        .FD_WEn(fd_we_n),
        .FD_REn(fd_re_n)
    );

    FDC FDC(
        .CLKSYS(clk),
        .FD_MRn(fd_mr_n),
        .FD_Din(fd_wdata),
        .FD_Dout(fd_rdata),
        .FD_RS(fd_rs),
        .FD_DRQn(fd_drq_n),
        .FD_INTRQn(fd_intrq_n),
        .FD_CSn(FD_CSn),
        .FD_WEn(fd_we_n),
        .FD_REn(fd_re_n),

        .img_mounted(img_mounted),
        .img_readonly(img_readonly),
        .img_size(img_size),
        .disk_index(disk_index),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

endmodule
