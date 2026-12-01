// Northstar Advantage system: Z80A (T80s, 4 MHz), memory mapping registers,
// 4 KB boot PROM, 64 KB main RAM (SDRAM), 20 KB display RAM, I/O decode,
// floppy controller with track buffer, 8035 aux processor and video.
//
// Memory map: A15:A14 select a mapping register, page = {reg[7], reg[2:0]}:
//   0..3 main RAM 16 KB pages, 8 display RAM first 16 KB, 9 its last 4 KB,
//   C..F boot PROM, others read FFh.
// I/O map on A7:A4: 6x parity (bit 0 = 0: error), 8x floppy, 9x start scan,
//   Ax mapping registers, Bx clear display flag, Cx clear NMI, Dx status 2,
//   Ex status 1, Fx control. No I/O boards fitted (FFh).

module advantage_sys #(
    parameter CLK_HZ = 48_000_000,
    parameter STEP_INWARD_IS_1 = 1
) (
    input clk,
    input clk_vid,                      // 25.2 MHz video clock
    input reset,

    // boot PROM (4 KB) and aux ROM (2 KB) download
    input rom_wr,
    input [11:0] rom_waddr,
    input [7:0] rom_wdata,
    input arom_wr,
    input [10:0] arom_waddr,
    input [7:0] arom_wdata,

    // main RAM, toggle handshake (sdram_adapter)
    output reg ram_req_t,
    output reg ram_we,
    output reg [22:0] ram_addr,
    output reg [7:0] ram_din,
    input ram_ack_t,
    input [7:0] ram_dout,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    // per drive: [0] = drive 1, [1] = drive 2
    input [1:0] disk_mounted,
    input [1:0] mount_pulse,
    input [1:0] two_sided,

    // user_io block interface, slot 0 = drive 1, slot 1 = drive 2
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    input sd_buff_wr,
    output [7:0] sd_buff_din,

    output pix,
    output hsync,
    output vsync,
    output hblank,
    output vblank,
    output ce_pix,
    output audio,

    // status LEDs
    output motor_led,
    output aux_led,
    output rd_ok_led,
    output rd_err_led,
    output wr_led,
    output flush_led
);

    ///////////////////   CPU   ///////////////////

    reg [3:0] cen_cnt;
    reg cen;

    always @(posedge clk) begin
        cen <= 1'b0;
        if (cen_cnt == 4'd11) begin
            cen_cnt <= 4'd0;
            cen <= 1'b1;
        end else begin
            cen_cnt <= cen_cnt + 4'd1;
        end
    end

    wire [15:0] A;
    wire [7:0] DO;
    reg [7:0] DI;
    wire M1_n;
    wire MREQ_n;
    wire IORQ_n;
    wire RD_n;
    wire WR_n;
    wire WAIT_n;
    wire INT_n;
    wire NMI_n;

    T80s #(
        .Mode(0),
        .T2Write(1),
        .IOWait(1))
    cpu(
        .RESET_n(~reset),
        .CLK(clk),
        .CEN(cen),

        .WAIT_n(WAIT_n),
        .INT_n(INT_n),
        .NMI_n(NMI_n),
        .BUSRQ_n(1'b1),

        .M1_n(M1_n),
        .MREQ_n(MREQ_n),
        .IORQ_n(IORQ_n),
        .RD_n(RD_n),
        .WR_n(WR_n),
        .RFSH_n(),
        .HALT_n(),
        .BUSAK_n(),

        .A(A),
        .DI(DI),
        .DO(DO)
    );

    wire inta = ~M1_n & ~IORQ_n;
    wire io_rd = ~IORQ_n & ~RD_n & M1_n;
    wire io_wr = ~IORQ_n & ~WR_n & M1_n;
    wire mem_rd = ~MREQ_n & ~RD_n;
    wire mem_wr = ~MREQ_n & ~WR_n;

    ///////////////////   REGISTERS   ///////////////////

    reg [7:0] map0;
    reg [7:0] map1;
    reg [7:0] map2;
    reg [7:0] map3;
    reg [7:0] ctrl;
    reg [7:0] start_scan;
    reg nmi_active;
    reg disp_flag;

    // OUT data is taken at the end of the cycle
    reg io_wr_d;
    reg io_rd_d;
    reg [7:0] wa;
    reg [7:0] wd;

    always @(posedge clk) begin
        io_wr_d <= io_wr;
        io_rd_d <= io_rd;
        if (io_wr) begin
            wa <= A[7:0];
            wd <= DO;
        end
    end

    wire io_wr_f = ~io_wr & io_wr_d;
    wire io_rd_p = io_rd & ~io_rd_d;

    wire [7:0] mreg = (A[15:14] == 2'd0) ? map0 :
                      (A[15:14] == 2'd1) ? map1 :
                      (A[15:14] == 2'd2) ? map2 :
                      map3;
    wire [3:0] page = {mreg[7], mreg[2:0]};

    reg dc_wr;
    reg [7:0] dc_din;
    reg rdflag_set;
    reg wrflag_set;

    wire rdflag_clr = io_rd_p & (A[7:4] == 4'h8) & (A[1:0] == 2'd2);
    wire beep_start = io_rd_p & (A[7:4] == 4'h8) & (A[1:0] == 2'd3);
    wire disp_clr = (io_rd_p & (A[7:4] == 4'hB)) | (io_wr_f & (wa[7:4] == 4'hB));
    wire nmi_clr = (io_rd_p & (A[7:4] == 4'hC)) | (io_wr_f & (wa[7:4] == 4'hC));

    always @(posedge clk) begin
        dc_wr <= 1'b0;
        rdflag_set <= 1'b0;
        wrflag_set <= 1'b0;
        if (reset) begin
            map0 <= 8'h00;
            map1 <= 8'h00;
            map2 <= 8'h00;
            map3 <= 8'h00;
            ctrl <= 8'h10;
            start_scan <= 8'h00;
        end else if (io_wr_f) begin
            case (wa[7:4])
                4'h8: begin
                    if (wa[1:0] == 2'd1) begin
                        dc_wr <= 1'b1;
                        dc_din <= wd;
                    end
                    if (wa[1:0] == 2'd2) rdflag_set <= 1'b1;
                    if (wa[1:0] == 2'd3) wrflag_set <= 1'b1;
                end
                4'h9: start_scan <= wd;
                4'hA: begin
                    case (wa[1:0])
                        2'd0: map0 <= wd;
                        2'd1: map1 <= wd;
                        2'd2: map2 <= wd;
                        2'd3: map3 <= wd;
                    endcase
                end
                4'hF: ctrl <= wd;
                default: ;
            endcase
        end
    end

    // NMI is asserted by reset and cleared by any access to Cx
    always @(posedge clk) begin
        if (reset) nmi_active <= 1'b1;
        else if (nmi_clr) nmi_active <= 1'b0;
    end

    assign NMI_n = ~nmi_active;

    wire vscan_end;

    always @(posedge clk) begin
        if (disp_clr) disp_flag <= 1'b0;
        if (vscan_end) disp_flag <= 1'b1;
    end

    ///////////////////   FLOPPY   ///////////////////

    wire hole;
    wire serial_data;
    wire wp;
    wire track0;
    wire sync_ready;
    wire data_ready;
    wire data_from_buf;
    wire [7:0] data_const;
    wire fd_drv;
    wire [6:0] fd_ltrk0;
    wire [6:0] fd_ltrk1;
    wire [9:0] fd_rd_ptr;
    wire [3:0] fd_rd_sec;
    wire fd_sel_mounted;
    wire motors_on;

    wire fd_sync_rd = io_rd & (A[7:4] == 4'h8) & (A[1:0] == 2'd1);
    wire fd_data_rd = io_rd & (A[7:4] == 4'h8) & (A[1:0] == 2'd0);
    wire fd_data_wr = io_wr & (A[7:4] == 4'h8) & (A[1:0] == 2'd0);
    wire wr_taken = io_wr_f & (wa[7:4] == 4'h8) & (wa[1:0] == 2'd0);

    reg fd_sync_rd_d;
    reg fd_data_rd_d;

    always @(posedge clk) begin
        fd_sync_rd_d <= fd_sync_rd;
        fd_data_rd_d <= fd_data_rd;
    end

    wire sync_taken = fd_sync_rd_d & ~fd_sync_rd;
    wire data_taken = fd_data_rd_d & ~fd_data_rd;

    // the selected drive's track buffer serves the read path
    wire buf_ok0;
    wire buf_ok1;
    wire [7:0] buf_byte0;
    wire [7:0] buf_byte1;
    wire buf_ok = fd_drv ? buf_ok1 : buf_ok0;
    wire [7:0] buf_byte = fd_drv ? buf_byte1 : buf_byte0;
    wire [7:0] fd_dval = data_from_buf ? buf_byte : data_const;

    wire wr_ready;
    wire fd_wr_en;
    wire fd_wr_drv;
    wire [3:0] fd_wr_sec;
    wire [8:0] fd_wr_off;
    wire [7:0] fd_wr_data;
    wire fd_wr_commit;
    wire [3:0] fd_wr_commit_sec;
    wire fd_wr_commit_drv;

    floppy_ctrl #(
        .CLK_HZ(CLK_HZ),
        .STEP_INWARD_IS_1(STEP_INWARD_IS_1))
    fdc(
        .clk(clk),
        .reset(reset),

        .dc_wr(dc_wr),
        .dc_din(dc_din),
        .rdflag_set(rdflag_set),
        .rdflag_clr(rdflag_clr),

        .wrflag_set(wrflag_set),
        .wr_taken(wr_taken),
        .wr_val(wd),
        .wr_ready(wr_ready),
        .wr_en(fd_wr_en),
        .wr_sec(fd_wr_sec),
        .wr_off(fd_wr_off),
        .wr_data(fd_wr_data),
        .wr_drv(fd_wr_drv),
        .wr_commit(fd_wr_commit),
        .wr_commit_sec(fd_wr_commit_sec),
        .wr_commit_drv(fd_wr_commit_drv),

        .motors_on(motors_on),
        .mounted(disk_mounted),
        .two_sided(two_sided),

        .hole(hole),
        .serial_data(serial_data),
        .wp(wp),
        .track0(track0),

        .sync_taken(sync_taken),
        .sync_ready(sync_ready),
        .data_taken(data_taken),
        .data_val(fd_dval),
        .buf_ok(buf_ok),
        .rd_sec(fd_rd_sec),
        .data_ready(data_ready),
        .data_from_buf(data_from_buf),
        .data_const(data_const),

        .drv(fd_drv),
        .ltrk0(fd_ltrk0),
        .ltrk1(fd_ltrk1),
        .rd_ptr(fd_rd_ptr),
        .sel_mounted(fd_sel_mounted)
    );

    wire [31:0] tb_lba0;
    wire [31:0] tb_lba1;
    wire tb_rd0;
    wire tb_rd1;
    wire tb_wr0;
    wire tb_wr1;
    wire [7:0] tb_din0;
    wire [7:0] tb_din1;
    wire tb_ack0;
    wire tb_ack1;
    wire tb_strobe0;
    wire tb_strobe1;
    wire [8:0] tb_addr0;
    wire [8:0] tb_addr1;
    wire tb_flushing0;
    wire tb_flushing1;

    track_buf tbuf0(
        .clk(clk),
        .reset(reset),

        .active(motors_on & fd_sel_mounted & ~fd_drv),
        .ltrk(fd_ltrk0),
        .mount_clr(mount_pulse[0]),

        .rd_ptr(fd_rd_ptr),
        .rd_sec(fd_rd_sec),
        .byte_q(buf_byte0),
        .buf_ok(buf_ok0),

        .wr_en(fd_wr_en & ~fd_wr_drv),
        .wr_sec(fd_wr_sec),
        .wr_off(fd_wr_off),
        .wr_data(fd_wr_data),
        .wr_commit(fd_wr_commit & ~fd_wr_commit_drv),
        .wr_commit_sec(fd_wr_commit_sec),
        .flushing(tb_flushing0),

        .sd_lba(tb_lba0),
        .sd_rd(tb_rd0),
        .sd_wr(tb_wr0),
        .sd_ack(tb_ack0),
        .sd_buff_addr(tb_addr0),
        .sd_dout(sd_buff_dout),
        .sd_dout_strobe(tb_strobe0),
        .sd_din(tb_din0)
    );

    track_buf tbuf1(
        .clk(clk),
        .reset(reset),

        .active(motors_on & fd_sel_mounted & fd_drv),
        .ltrk(fd_ltrk1),
        .mount_clr(mount_pulse[1]),

        .rd_ptr(fd_rd_ptr),
        .rd_sec(fd_rd_sec),
        .byte_q(buf_byte1),
        .buf_ok(buf_ok1),

        .wr_en(fd_wr_en & fd_wr_drv),
        .wr_sec(fd_wr_sec),
        .wr_off(fd_wr_off),
        .wr_data(fd_wr_data),
        .wr_commit(fd_wr_commit & fd_wr_commit_drv),
        .wr_commit_sec(fd_wr_commit_sec),
        .flushing(tb_flushing1),

        .sd_lba(tb_lba1),
        .sd_rd(tb_rd1),
        .sd_wr(tb_wr1),
        .sd_ack(tb_ack1),
        .sd_buff_addr(tb_addr1),
        .sd_dout(sd_buff_dout),
        .sd_dout_strobe(tb_strobe1),
        .sd_din(tb_din1)
    );

    sd_mux sdmux(
        .clk(clk),
        .reset(reset),

        .lba0(tb_lba0),
        .rd0(tb_rd0),
        .wr0(tb_wr0),
        .din0(tb_din0),
        .ack0(tb_ack0),
        .strobe0(tb_strobe0),
        .addr0(tb_addr0),

        .lba1(tb_lba1),
        .rd1(tb_rd1),
        .wr1(tb_wr1),
        .din1(tb_din1),
        .ack1(tb_ack1),
        .strobe1(tb_strobe1),
        .addr1(tb_addr1),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_din(sd_buff_din),
        .sd_ack(sd_ack),
        .sd_dout_strobe(sd_buff_wr),
        .sd_buff_addr(sd_buff_addr)
    );

    ///////////////////   AUX PROCESSOR   ///////////////////

    wire mark;
    wire kb_int;
    wire aux_alive;
    wire [7:0] status2;
    wire [3:0] kbd_col;
    wire [7:0] rows_n;

    aux_8035 aux(
        .clk(clk),
        .reset(reset),
        .ctrl(ctrl),

        .rom_wr(arom_wr),
        .rom_waddr(arom_waddr),
        .rom_wdata(arom_wdata),

        .hole(hole),
        .rows_n(rows_n),
        .kbd_col(kbd_col),

        .status2(status2),
        .mark(mark),
        .motors_on(motors_on),
        .kb_int(kb_int),
        .alive(aux_alive)
    );

    kbd_matrix kbm(
        .clk(clk),
        .reset(reset),

        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),

        .col_sel(kbd_col),
        .rows_n(rows_n)
    );

    ///////////////////   VIDEO   ///////////////////

    wire [14:0] vaddr;
    reg [7:0] vq_v;

    // start_scan and the blank bit are quasi-static: plain 2-FF synchronisers
    reg [7:0] start_scan_m;
    reg [7:0] start_scan_v;
    reg blank_m;
    reg blank_v;

    always @(posedge clk_vid) begin
        start_scan_m <= start_scan;
        start_scan_v <= start_scan_m;
        blank_m <= ctrl[5];
        blank_v <= blank_m;
    end

    wire vscan_end_v;

    // free running, so the OSD keeps a stable picture while the CPU is in reset
    video_gen vid(
        .clk(clk_vid),
        .reset(1'b0),

        .start_scan(start_scan_v),
        .blank(blank_v),

        .vaddr(vaddr),
        .vdata(vq_v),

        .pix(pix),
        .hsync(hsync),
        .vsync(vsync),
        .hblank(hblank),
        .vblank(vblank),
        .vscan_end(vscan_end_v),
        .ce_pix(ce_pix)
    );

    // frame pulse back to the CPU clock (display flag) through a toggle
    reg vscan_tgl = 1'b0;
    reg [2:0] vscan_sync = 3'b000;

    always @(posedge clk_vid) begin
        if (vscan_end_v) vscan_tgl <= ~vscan_tgl;
    end

    always @(posedge clk) begin
        vscan_sync <= {vscan_sync[1:0], vscan_tgl};
    end

    assign vscan_end = vscan_sync[2] ^ vscan_sync[1];

    ///////////////////   ROM / DISPLAY RAM   ///////////////////

    reg [7:0] rom [0:4095];
    reg [7:0] rom_q;

    always @(posedge clk) begin
        if (rom_wr) rom[rom_waddr] <= rom_wdata;
        rom_q <= rom[A[11:0]];
    end

    // a single array: a second copy for the video side does not fit in M9K
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] vram [0:20479];
    reg [7:0] vram_q;

    wire vram_sel = (page == 4'd8) | (page == 4'd9);
    wire [14:0] va = (page == 4'd8) ? {1'b0, A[13:0]} : {3'b100, A[11:0]};
    wire [14:0] vaddr_c = (vaddr[14:8] >= 7'd80) ? 15'd0 : vaddr;

    always @(posedge clk) begin
        if (mem_wr & vram_sel) vram[va] <= DO;
        vram_q <= vram[va];
    end

    always @(posedge clk_vid) begin
        vq_v <= vram[vaddr_c];
    end

    ///////////////////   MAIN RAM   ///////////////////

    wire is_ram = (page[3:2] == 2'b00);
    wire is_rom = (page[3:2] == 2'b11);
    wire cpu_cyc = (mem_rd & ~nmi_active & is_ram) | (mem_wr & is_ram);

    reg req_pend;
    reg cpu_issued;

    wire req_done = (ram_ack_t == ram_req_t);
    wire cpu_issue = cpu_cyc & ~req_pend & ~cpu_issued;
    wire ram_done = cpu_cyc & cpu_issued & ~req_pend;

    // one SDRAM access per CPU bus cycle; ram_req_t is not reset (the adapter resyncs)
    always @(posedge clk) begin
        if (reset) begin
            req_pend <= 1'b0;
            cpu_issued <= 1'b0;
        end else begin
            if (req_pend) begin
                if (req_done) req_pend <= 1'b0;
            end else if (cpu_issue) begin
                ram_req_t <= ~ram_req_t;
                ram_we <= mem_wr;
                ram_addr <= {7'd0, page[1:0], A[13:0]};
                ram_din <= DO;
                req_pend <= 1'b1;
                cpu_issued <= 1'b1;
            end
            if (!cpu_cyc) cpu_issued <= 1'b0;
        end
    end

    ///////////////////   PARITY   ///////////////////

    // Main RAM parity, port 6x: OUT bit 1 enables checking and any OUT clears the
    // error; IN bit 0 = 0 is a latched parity error. A byte never written since
    // power-up has bad parity, like fresh DRAM: the boot PROM's cold-start self
    // test reads RAM before writing it and expects the error (§25).
    reg pvalid [0:65535];
    reg pv_q;
    reg pv_chk;
    reg par_en;
    reg perr;

    integer pi;
    integer pj;

    initial begin
        for (pi = 0; pi < 16; pi = pi + 1)
            for (pj = 0; pj < 4096; pj = pj + 1)
                pvalid[pi*4096 + pj] = 1'b0;
    end

    wire [15:0] ram_word = {page[1:0], A[13:0]};

    always @(posedge clk) begin
        if (cpu_issue & mem_wr) pvalid[ram_word] <= 1'b1;
        pv_q <= pvalid[ram_word];
        pv_chk <= cpu_issue & ~mem_wr;
    end

    always @(posedge clk) begin
        if (reset) begin
            par_en <= 1'b0;
            perr <= 1'b0;
        end else if (io_wr_f & (wa[7:4] == 4'h6)) begin
            par_en <= wd[1];
            perr <= 1'b0;
        end else if (pv_chk & ~pv_q & par_en) begin
            perr <= 1'b1;
        end
    end

    ///////////////////   WAIT / INTERRUPTS   ///////////////////

    // disk port WAITs (manual: IN 80/81 and OUT 80 wait for the controller),
    // released by a 300 ms watchdog
    localparam WD_MAX = (CLK_HZ/1000)*300;

    reg [24:0] wd_cnt;

    wire disk_wait = (fd_sync_rd & ~sync_ready) | (fd_data_rd & ~data_ready) | (fd_data_wr & ~wr_ready);
    wire wd_hit = (wd_cnt >= WD_MAX);
    wire ram_wait = cpu_cyc & ~ram_done;

    always @(posedge clk) begin
        if (!disk_wait) wd_cnt <= 25'd0;
        else if (!wd_hit) wd_cnt <= wd_cnt + 25'd1;
    end

    assign WAIT_n = ~((disk_wait & ~wd_hit) | ram_wait);
    assign INT_n = ~(kb_int | (ctrl[7] & disp_flag));

    ///////////////////   DATA BUS   ///////////////////

    // status 1 bit 3 is the raw hole pulse
    wire [7:0] status1 = {serial_data, mark, track0, wp, hole, disp_flag, 1'b1, kb_int};

    always @* begin
        DI = 8'hFF;
        if (inta) begin
            DI = 8'hFF;
        end else if (io_rd) begin
            case (A[7:4])
                4'h8: DI = (A[1:0] == 2'd0) ? fd_dval : (A[1:0] == 2'd1) ? 8'hFB : 8'hFF;
                4'h6: DI = {7'h7F, ~perr};
                4'hD: DI = status2;
                4'hE: DI = status1;
                default: DI = 8'hFF;
            endcase
        end else if (nmi_active | is_rom) begin
            DI = rom_q;
        end else if (vram_sel) begin
            DI = vram_q;
        end else if (is_ram) begin
            DI = ram_dout;
        end
    end

    ///////////////////   SPEAKER   ///////////////////

    // control bit 6 plus the 1920 Hz / 0.5 s beep started by IN 83
    localparam HALF_PERIOD = CLK_HZ/3840;

    reg [24:0] beep_cnt;
    reg [13:0] tone_cnt;
    reg beep_sq;

    always @(posedge clk) begin
        if (beep_start) beep_cnt <= CLK_HZ/2;
        else if (beep_cnt != 0) beep_cnt <= beep_cnt - 25'd1;

        if (beep_cnt != 0) begin
            if (tone_cnt == HALF_PERIOD-1) begin
                tone_cnt <= 14'd0;
                beep_sq <= ~beep_sq;
            end else begin
                tone_cnt <= tone_cnt + 14'd1;
            end
        end else begin
            tone_cnt <= 14'd0;
            beep_sq <= 1'b0;
        end
    end

    assign audio = ctrl[6] ^ beep_sq;

    ///////////////////   LEDS   ///////////////////

    // read outcome at IN 82: 548+ = field complete, 35..547 = address rejected or aborted
    wire ev_rd_ok = rdflag_clr & (fd_rd_ptr >= 10'd548);
    wire ev_rd_err = (rdflag_clr & (fd_rd_ptr >= 10'd35) & (fd_rd_ptr <= 10'd547)) | (wd_hit & disk_wait);

    assign motor_led = motors_on;
    assign aux_led = aux_alive;

    led_stretch #(
        .CLKS(CLK_HZ/10))
    rd_ok_str(
        .clk(clk),
        .event_in(ev_rd_ok),
        .led(rd_ok_led)
    );

    led_stretch #(
        .CLKS(CLK_HZ/10))
    rd_err_str(
        .clk(clk),
        .event_in(ev_rd_err),
        .led(rd_err_led)
    );

    led_stretch #(
        .CLKS(CLK_HZ/10))
    wr_str(
        .clk(clk),
        .event_in(fd_wr_commit),
        .led(wr_led)
    );

    led_stretch #(
        .CLKS(CLK_HZ/10))
    flush_str(
        .clk(clk),
        .event_in(tb_flushing0 | tb_flushing1),
        .led(flush_led)
    );

endmodule
