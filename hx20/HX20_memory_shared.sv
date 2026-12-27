// HX20_memory_shared.sv of the MiSTer core. The changes for this port:
//  - the RAM and the ROM of the master CPU are outside, in the SDRAM
//  - the internal RAM of the CPUs and the RAM of the clock are in block RAM
//  - the country is chosen by the DIP switches in the key matrix
//  - without a time from the io controller, the clock registers keep what the CPU writes

module hx20_memory_shared
(
    input  wire        clk,
    input  wire        cpu_ce,
    input  wire        cpu_bus_ce,
    input  wire        e_bus_ce,     // one real E cycle (614.4 kHz)
    input  wire        t2_bus_ce,    // 1.2288 MHz peripheral time base
    input  wire        reset,

    input  wire [15:0] addr0,
    input  wire [7:0]  data_in0,
    output reg  [7:0]  data_out0,
    input  wire        rw0,

    input  wire [15:0] addr1,
    input  wire [7:0]  data_in1,
    output reg  [7:0]  data_out1,
    input  wire        rw1,
    output wire        irq_key,
    output wire        sci_route,     // master P22: SCI talks to the slave
    input  wire        tout0,        // master timer output compare pin
    input  wire        tout0_strobe,
    input  wire        tout1,        // slave timer output compare pin
    input  wire        tout1_strobe,
    input  wire [79:0] host_key_matrix,
    input  wire        host_keyboard_enable,
    input  wire [64:0] host_rtc,
    // Battery-backed RAM file (hx20_backup): one byte of the master's
    // $0040-$3FFF (RTC registers and RAM, internal RAM, main RAM).
    input  wire        exp_ram,       // 16 KB expansion RAM at $4000-$7FFF
    input  wire        opt_rom,       // option ROM at $6000-$7FFF, without exp_ram
    input  wire [14:0] bk_addr,
    input  wire        bk_we,
    input  wire [7:0]  bk_wdata,
    output reg  [7:0]  bk_rdata,      // below $0100, two clocks after bk_addr
    // ROM of the slave CPU
    input  wire        secrom_wr,
    input  wire [11:0] secrom_waddr,
    input  wire [7:0]  secrom_din,
    // RAM and ROM of the master CPU, in the SDRAM
    output wire        ext_sel,
    output wire        ext_ram,
    output wire        ext_opt,
    input  wire [7:0]  ext_dout,
    // External cassette (CAS1:) tape deck interface (hx20_tape_player)
    input  wire        tape_mounted,
    input  wire        tape_inserted,
    input  wire        tape_level,
    input  wire [16:0] tape_rate,
    output reg         tape_step,
    output wire        tape_motor,
    output wire        tape_out,      // slave P33 (cassette write data)
    output wire        tape_out_en,   // slave P33 configured as output
    // Internal microcassette (CAS0:) -- hx20_microcassette + second deck
    input  wire        cas0_active,   // CAS0 image mounted: real pins, no fakes
    input  wire        cas0_p20,      // tape read data (slave P20)
    input  wire        cas0_p40,      // tape running (slave P40)
    input  wire        cas0_p46,      // controller status (slave P46)
    input  wire        cas0_mi1,      // count signal (master P17)
    output reg  [15:0] slave_cycles,  // free-running slave E-cycle count
    output wire [7:0]  slave_p4,      // slave port 4 data register
    output wire        slave_p21,     // slave P21 (output compare level)
    input  wire [6:0]  lcd_pix_x,
    input  wire [5:0]  lcd_pix_y,
    output reg         lcd_pix_on,
    output wire [7:0]  dbg_ksc_out,

    output wire        dbg_piezo_out
);

// The slave CPU runs in single-chip mode, as on the real HX-20: it only sees
// its own registers ($0000-$001F), internal RAM ($0080-$00FF) and mask ROM
// ($F000-$FFFF).  It has no access to the master's RAM.

    reg [7:0] low_io [0:63];
    reg [7:0] low_io1 [0:31];
    reg [7:0] clock_regs [0:13];
    // Main-CPU low-page register model (manual 3.3.4 / 3.5.8):
    // 0x0020 KSC   : keyboard scan output (active-low column select)
    // 0x0022 KRTN  : keyboard return inputs 0..7
    // 0x0026 CTRL  (MAME hx20.cpp):
    // [2:0]=LCD CS (0 none, 1..n chip index), [3]=LCD C/_D,
    // [4]=KEY INT MASK, [5]=SERIAL POUT, [6]=MO1, [7]=MO2.
    // 0x0028 STAT  : [1:0]=KRTN9..8, [6]=_PWSW, [7]=_BUSY.
    // 0x002A LCDIF : LCD data byte write.
    reg [7:0] ksc_out;
    // Keyboard matrix model: key_matrix[col][row], 1 means pressed.
    reg [9:0] key_matrix [0:7];
    reg [7:0] krtn_lo_in;
    reg [1:0] krtn_hi_in;
    reg       pw_sw_in;
    reg       busy_so_in;
    reg [13:0] lcd_serial_cycles_left;
    reg [2:0]  lcd_serial_chip;
    reg [6:0]  lcd_serial_ptr;
    reg [3:0]  lcd_clock_tick;
    reg [7:0] control_26;
    reg [2:0] lcd_chip_sel;
    reg       lcd_cd;
    // CPU-side copy of the LCD controller RAM (readback and pixel set/clear),
    // in block RAM next to lcd_scan_mem (video side). One registered read
    // port: serial readback address, or the pending pixel read-modify-write.
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] lcd_cpu_mem [0:1023];
    reg [7:0] lcd_cpu_q;
    // Single write port shared by both LCD copies (data writes and pixel
    // set/clear never fall in the same clock): keeps them inferable as RAM.
    reg       lcd_w_en;
    reg [9:0] lcd_w_addr;
    reg [7:0] lcd_w_data;
    reg       lcd_rmw_go, lcd_rmw_wr, lcd_rmw_set;
    reg [9:0] lcd_rmw_addr;
    reg [2:0] lcd_rmw_bit;
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] lcd_scan_mem [0:1023];
    reg [6:0] lcd_ptr [0:5];
    reg [9:0] lcd_scan_addr_a;
    reg [7:0] lcd_scan_q_a;
    reg [2:0] lcd_scan_bit_q;
    reg [2:0] lcd_scan_bit_qq;
    reg       lcd_scan_valid_q;
    reg       lcd_scan_valid_qq;
    reg       lcd_shadow_valid;
    reg       lcd_cmd64_seen [0:5];
    reg       lcd_cmd63_seen [0:5];
    reg [5:0] lcd_direct_col [0:5];
    reg [3:0] lcd_direct_row_base [0:5];
    reg       lcd_direct_pending [0:5];
    // Minimal slave peripheral input stubs (hex20-style).
    // Printer: P17 timing input, P16 reset/home input.
    reg       slv_prn_ts_in;
    reg       slv_prn_rs_in;
    reg [8:0] slv_prn_pulse_ctr;
    reg [7:0] slv_prn_head_pos;
    // Cassette load input to slave P32 (PORT3 bit2), idle low.
    reg       slv_cas_in;
    // RS232 load input to slave P20 (PORT2 bit0), idle high.
    reg       slv_rs232_in;
    // ------------------------------------------------------------------
    // External cassette (CAS1:) tape deck, hex20-style.
    // hx20_tape_player streams a mounted WAV; while the slave drives the
    // remote/motor line P30 low, one sample is consumed per
    // tape_rate/614400 slave E-cycles (E-cycles counted via the slave FRC
    // tick) and its level drives P32.  The real slave ROM (F793/F838/F894)
    // decodes the FSK signal and talks to the master over SCI exactly as on
    // hardware, so the synthetic SCI responder is disabled while a tape is
    // mounted.
    // ------------------------------------------------------------------
    reg [20:0] tape_acc = 21'd0;
    initial tape_step = 1'b0;
    assign tape_motor = low_io1[7'h04][0] && !low_io1[7'h06][0];
    assign tape_out_en = low_io1[7'h04][3];
    assign slave_p4    = low_io1[7'h07];
    assign slave_p21   = low_io1[7'h03][1];
    initial slave_cycles = 16'd0;
    assign tape_out    = low_io1[7'h04][3] & low_io1[7'h06][3];
    function automatic [7:0] rtc_bcd_to_bin(input [7:0] bcd_value);
        reg [7:0] tens_times_ten;
        begin
            tens_times_ten = ({4'd0, bcd_value[7:4]} << 3) + ({4'd0, bcd_value[7:4]} << 1);
            rtc_bcd_to_bin = tens_times_ten + {4'd0, bcd_value[3:0]};
        end
    endfunction

    function automatic [7:0] rtc_hex20_value(
        input [3:0] idx,
        input [7:0] reg_b,
        input [64:0] rtc,
        input [7:0] fallback
    );
        reg       binary_mode;
        reg       hour_mode_24;
        reg [7:0] sec_bcd;
        reg [7:0] min_bcd;
        reg [7:0] hour_bcd;
        reg [7:0] date_bcd;
        reg [7:0] month_bcd;
        reg [7:0] year_bcd;
        reg [7:0] hour_bin;
        reg [7:0] week_day;
        begin
            binary_mode = reg_b[2];
            hour_mode_24 = reg_b[1];
            sec_bcd = rtc[7:0];
            min_bcd = rtc[15:8];
            hour_bcd = rtc[23:16];
            date_bcd = rtc[31:24];
            month_bcd = rtc[39:32];
            year_bcd = rtc[47:40];
            hour_bin = rtc_bcd_to_bin(hour_bcd);
            week_day = rtc[55:48];
            case (idx)
                4'h0: rtc_hex20_value = binary_mode ? rtc_bcd_to_bin(sec_bcd) : sec_bcd;
                4'h1: rtc_hex20_value = 8'h00;
                4'h2: rtc_hex20_value = binary_mode ? rtc_bcd_to_bin(min_bcd) : min_bcd;
                4'h3: rtc_hex20_value = 8'h00;
                4'h4: begin
                    if (hour_mode_24) begin
                        rtc_hex20_value = binary_mode ? hour_bin : hour_bcd;
                    end else if (hour_bin > 8'd12) begin
                        rtc_hex20_value = (binary_mode ? hour_bin : hour_bcd) | 8'h80;
                    end else begin
                        rtc_hex20_value = binary_mode ? hour_bin : hour_bcd;
                    end
                end
                4'h5: rtc_hex20_value = 8'h00;
                4'h6: rtc_hex20_value = week_day;
                4'h7: rtc_hex20_value = binary_mode ? rtc_bcd_to_bin(date_bcd) : date_bcd;
                4'h8: rtc_hex20_value = binary_mode ? rtc_bcd_to_bin(month_bcd) : month_bcd;
                4'h9: rtc_hex20_value = binary_mode ? rtc_bcd_to_bin(year_bcd) : year_bcd;
                default: rtc_hex20_value = fallback;
            endcase
        end
    endfunction

    // HX-20 RAM at $0000-$3FFF. With the expansion unit's 16 KB RAM
    // (exp_ram, its full-RAM settings) $4000-$7FFF is RAM too, and the
    // internal option ROM there is off; without it the option ROM is at
    // $6000-$7FFF, and what is not fitted reads $FF.
    wire      ram_top_ok   = exp_ram ? !addr0[15] : (addr0 < 16'h4000);
    wire      cpu0_ram_sel = (addr0 >= 16'h0100) && ram_top_ok;
    // The RTC RAM and the internal RAM of the CPUs. The master CPU has its registers up to $4D,
    // and the slave CPU up to $1F.
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] iram0 [0:255];
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] iram1 [0:255];
    reg [7:0] iram0_q;
    reg [7:0] iram0_qb;
    reg [7:0] iram1_q;
    reg [3:0] bk_reg;
    reg       bk_clock;

    integer n;
    initial for (n = 0; n < 256; n = n + 1) begin
        iram0[n] = 8'h00;
        iram1[n] = 8'h00;
    end

    always @(posedge clk) begin
        if (e_bus_ce && !rw0 && addr0 >= 16'h004E && addr0 < 16'h0100) iram0[addr0[7:0]] <= data_in0;
        iram0_q <= iram0[addr0[7:0]];
    end

    always @(posedge clk) begin
        if (bk_we && bk_addr >= 15'h004E && bk_addr < 15'h0100) iram0[bk_addr[7:0]] <= bk_wdata;
        iram0_qb <= iram0[bk_addr[7:0]];
        bk_reg   <= bk_addr[3:0];
        bk_clock <= bk_addr[7:0] < 8'h4E;
        bk_rdata <= bk_clock ? clock_regs[bk_reg] : iram0_qb;
    end

    always @(posedge clk) begin
        if (e_bus_ce && !rw1 && addr1 >= 16'h0020 && addr1 < 16'h0100) iram1[addr1[7:0]] <= data_in1;
        iram1_q <= iram1[addr1[7:0]];
    end

    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] secrom [0:4095];
    reg [7:0] secrom_q_a;

    always @(posedge clk) begin
        if (secrom_wr) secrom[secrom_waddr] <= secrom_din;
        secrom_q_a <= secrom[addr1[11:0]];
    end

    wire   cpu0_opt_sel = opt_rom & ~exp_ram & addr0[15:13] == 3'b011;
    assign ext_sel = addr0[15] | cpu0_ram_sel | cpu0_opt_sel;
    assign ext_ram = cpu0_ram_sel;
    assign ext_opt = cpu0_opt_sel;

    function automatic [9:0] compute_krtn(input [7:0] ksc, input [9:0] c0, input [9:0] c1,
                                          input [9:0] c2, input [9:0] c3, input [9:0] c4,
                                          input [9:0] c5, input [9:0] c6, input [9:0] c7);
        reg [9:0] outv;
        reg [9:0] active_col;
        integer r;
        begin
            outv = 10'h3FF;
            // Match hex20 keyboard gate behavior:
            // KSC must be a single active-low line select (FE,FD,FB,F7,EF,DF,BF,7F).
            // 00/FF and any other values mean "no line selected".
            case (ksc)
                8'hFE: active_col = c0;
                8'hFD: active_col = c1;
                8'hFB: active_col = c2;
                8'hF7: active_col = c3;
                8'hEF: active_col = c4;
                8'hDF: active_col = c5;
                8'hBF: active_col = c6;
                8'h7F: active_col = c7;
                default: active_col = 10'h000;
            endcase
            for (r = 0; r < 10; r = r + 1) begin
                if (active_col[r]) begin
                    outv[r] = 1'b0;
                end
            end
            compute_krtn = outv;
        end
    endfunction

    wire [9:0] key_col0 = host_keyboard_enable ? host_key_matrix[9:0] : key_matrix[0];
    wire [9:0] key_col1 = host_keyboard_enable ? host_key_matrix[19:10] : key_matrix[1];
    wire [9:0] key_col2 = host_keyboard_enable ? host_key_matrix[29:20] : key_matrix[2];
    wire [9:0] key_col3 = host_keyboard_enable ?  host_key_matrix[39:30]             : key_matrix[3];
    wire [9:0] key_col4 = host_keyboard_enable ?  host_key_matrix[49:40]             : key_matrix[4];
    wire [9:0] key_col5 = host_keyboard_enable ?  host_key_matrix[59:50]             : key_matrix[5];
    wire [9:0] key_col6 = host_keyboard_enable ?  host_key_matrix[69:60]             : key_matrix[6];
    wire [9:0] key_col7 = host_keyboard_enable ?  host_key_matrix[79:70]             : key_matrix[7];

    wire [9:0] krtn_matrix = compute_krtn(ksc_out,
                                          key_col0, key_col1, key_col2, key_col3,
                                          key_col4, key_col5, key_col6, key_col7);
    // Ignore the DIP switches (row 9 of columns 0-3) when detecting "new key pressed" edges.
    wire key_any_now = (|(key_col0 & 10'h1FF)) |
                       (|(key_col1 & 10'h1FF)) |
                       (|(key_col2 & 10'h1FF)) |
                       (|(key_col3 & 10'h1FF)) | (|key_col4) |
                       (|key_col5) | (|key_col6) | (|key_col7);
    // Keyboard interrupt (master IRQ1, also seen on P15): a level, low
    // while LCDCTL ($26) bit 4 is set and any key is down. The ROM keeps
    // bit 4 set while no key is down; its handler ($F580) clears it on
    // entry and scans from the OCF timer until every key is released, then
    // sets it again ($F5C3). The scan leaves KSC at $00, so every key
    // reaches the return lines, so KSC is not looked at here.
    wire kb_irq_unmask = control_26[4];
    assign irq_key = kb_irq_unmask & key_any_now;
    // Main CPU P22 is PORT3 bit2 and controls SCI routing to the slave path.
    // Use effective output state (DDR bit set and data latch high), not raw latch.
    wire p22_port3_data2 = low_io[7'h01][2];
    wire p22_ddr3_bit2 = low_io[7'h03][2];
    wire p22_route_en = p22_port3_data2 & p22_ddr3_bit2;
    assign sci_route = p22_route_en;
    assign dbg_ksc_out = ksc_out;
    assign dbg_piezo_out = low_io1[7'h00][5] & low_io1[7'h02][5];

    function automatic [7:0] map_read_synth_cpu0_lo(input [15:0] a);
        begin
            if (a < 16'h0080) begin
                if (a == 16'h0020) begin
                    map_read_synth_cpu0_lo = ksc_out;
                end else if (a == 16'h0002) begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                    map_read_synth_cpu0_lo[2] = low_io1[16'h0006][4];
                    if (cas0_active) map_read_synth_cpu0_lo[7] = cas0_mi1;  // P17: MI1
                end else if (a == 16'h0003) begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                end else if (a == 16'h007D) begin
                    map_read_synth_cpu0_lo = iram0_q;
                end else if (a == 16'h0008) begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                end else if (a == 16'h0009) begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                end else if (a == 16'h000A) begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                end else if (a == 16'h0011) begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                end else if (a == 16'h0022) begin
                    map_read_synth_cpu0_lo = krtn_lo_in;
                end else if (a == 16'h0026) begin
                    map_read_synth_cpu0_lo = control_26;
                end else if (a == 16'h0028) begin
                    map_read_synth_cpu0_lo = {busy_so_in, pw_sw_in, 4'b1111, krtn_hi_in};
                end else if (a == 16'h002A || a == 16'h002B) begin
                    map_read_synth_cpu0_lo = 8'hFF;
                end else if (a >= 16'h0040 && a <= 16'h0049 && host_rtc[39:32] != 8'h00) begin
                    map_read_synth_cpu0_lo = rtc_hex20_value(a[3:0], clock_regs[4'hB], host_rtc, clock_regs[a[3:0]]);
                end else if (a >= 16'h0040 && a <= 16'h004D) begin
                    map_read_synth_cpu0_lo = clock_regs[a[3:0]];
                end else if (a >= 16'h004E) begin
                    map_read_synth_cpu0_lo = iram0_q;
                end else begin
                    map_read_synth_cpu0_lo = low_io[a[5:0]];
                end
            end else if (a < 16'h0100) begin
                map_read_synth_cpu0_lo = iram0_q;
            end else begin
                map_read_synth_cpu0_lo = 8'hFF;
            end
        end
    endfunction

    function automatic [7:0] map_read_synth_cpu1_lo(input [15:0] a);
        begin
            if (a < 16'h0080) begin
                if (a == 16'h0011) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                end else if (a == 16'h0002) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                    map_read_synth_cpu1_lo[7] = slv_prn_ts_in;
                    map_read_synth_cpu1_lo[6] = slv_prn_rs_in;
                end else if (a == 16'h0003) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                    if (!low_io1[16'h0001][0]) begin
                        map_read_synth_cpu1_lo[0] = cas0_active ? cas0_p20 : slv_rs232_in;
                    end
                end else if (a == 16'h0006) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                    map_read_synth_cpu1_lo[2] = slv_cas_in;
                end else if (a == 16'h0007 && cas0_active) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                    map_read_synth_cpu1_lo[0] = cas0_p40;   // tape running
                    map_read_synth_cpu1_lo[6] = cas0_p46;   // HSW / CNT
                    map_read_synth_cpu1_lo[7] = 1'b1;       // P47: no carrier
                end else if (a == 16'h0008) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                end else if (a == 16'h0009) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                end else if (a == 16'h000A) begin
                    map_read_synth_cpu1_lo = low_io1[a[4:0]];
                end else if (a == 16'h002A || a == 16'h002B) begin
                    map_read_synth_cpu1_lo = 8'hFF;
                end else begin
                    map_read_synth_cpu1_lo = a[5] | a[6] ? iram1_q : low_io1[a[4:0]];
                end
            end else if (a < 16'h0100) begin
                map_read_synth_cpu1_lo = iram1_q;
            end else begin
                map_read_synth_cpu1_lo = 8'hFF;
            end
        end
    endfunction

    reg [7:0] data_out0_next;
    reg [7:0] data_out1_next;

    always @(*) begin
        if (addr0 < 16'h0100) begin
            data_out0_next = map_read_synth_cpu0_lo(addr0);
        end else if (addr0 < 16'h8000) begin
            data_out0_next = cpu0_ram_sel | cpu0_opt_sel ? ext_dout : 8'hFF;
        end else if (addr0 >= 16'h8000) begin
            data_out0_next = ext_dout;
        end else begin
            data_out0_next = 8'hFF;
        end

        if (addr1 < 16'h0100) begin
            data_out1_next = map_read_synth_cpu1_lo(addr1);
        end else if (addr1 >= 16'hF000) begin
            data_out1_next = secrom_q_a;
        end else begin
            data_out1_next = 8'hFF;
        end
    end

    always @(*) begin
        data_out0 = data_out0_next;
        data_out1 = data_out1_next;
    end

    always @(posedge clk or posedge reset) begin : lcd_scan_ram_proc
        if (reset) begin
            lcd_scan_q_a <= 8'h00;
        end else begin
            lcd_scan_q_a <= lcd_scan_mem[lcd_scan_addr_a];
        end
    end

    always @(posedge clk) begin : lcd_ram_write_proc
        if (lcd_w_en) begin
            lcd_scan_mem[lcd_w_addr] <= lcd_w_data;
            lcd_cpu_mem[lcd_w_addr]  <= lcd_w_data;
        end
    end

    always @(posedge clk) begin : lcd_cpu_ram_proc
        lcd_cpu_q <= lcd_cpu_mem[(lcd_rmw_go || lcd_rmw_wr) ? lcd_rmw_addr : {lcd_serial_chip, lcd_serial_ptr}];
    end

    always @(posedge clk or posedge reset) begin : lcd_scanout_proc
        reg [2:0] chip_next;
        reg [6:0] ptr_next;
        if (reset) begin
            lcd_pix_on <= 1'b0;
            lcd_scan_addr_a <= 10'd0;
            lcd_scan_bit_q <= 3'd0;
            lcd_scan_bit_qq <= 3'd0;
            lcd_scan_valid_q <= 1'b0;
            lcd_scan_valid_qq <= 1'b0;
        end else begin
            // Stage 1 registers the LCD byte address, stage 2 uses the shadow
            // RAM byte that came back on the following cycle. This removes the
            // wide lcd_ram register mux from the live video path.
            lcd_pix_on <= (lcd_shadow_valid && lcd_scan_valid_qq) ? lcd_scan_q_a[lcd_scan_bit_qq] : 1'b0;

            chip_next = 3'd0;
            ptr_next = 7'd0;
            lcd_scan_bit_q <= lcd_pix_y[2:0];
            lcd_scan_bit_qq <= lcd_scan_bit_q;
            lcd_scan_valid_q <= (lcd_pix_x < 7'd120) && (lcd_pix_y < 6'd32);
            lcd_scan_valid_qq <= lcd_scan_valid_q;

            if (lcd_pix_x < 7'd40) begin
                chip_next = 3'd0;
                ptr_next = lcd_pix_x;
            end else if (lcd_pix_x < 7'd80) begin
                chip_next = 3'd1;
                ptr_next = lcd_pix_x - 7'd40;
            end else begin
                chip_next = 3'd2;
                ptr_next = lcd_pix_x - 7'd80;
            end

            if (lcd_pix_y[4]) chip_next = chip_next + 3'd3;
            if (lcd_pix_y[3]) ptr_next = ptr_next + 7'd64;

            lcd_scan_addr_a <= {chip_next, ptr_next};
        end
    end

    always @(posedge clk) begin

        if (reset) begin
            integer c;
            integer k;
            ksc_out <= 8'h00;
            control_26 <= 8'h10;
            krtn_lo_in <= 8'hFF;
            krtn_hi_in <= 2'b11;
            pw_sw_in <= 1'b1;
            busy_so_in <= 1'b1;
            lcd_serial_cycles_left <= 14'd0;
            lcd_serial_chip <= 3'd0;
            lcd_serial_ptr <= 7'd0;
            lcd_rmw_go <= 1'b0;
            lcd_rmw_wr <= 1'b0;
            lcd_w_en <= 1'b0;
            lcd_clock_tick <= 4'd0;
            lcd_shadow_valid <= 1'b0;
            for (k = 0; k < 64; k = k + 1) begin
                low_io[k] = 8'h00;
            end
            for (k = 0; k < 32; k = k + 1) begin
                low_io1[k] = 8'h00;
            end
            // The RTC ($40-$7F) and the master's internal RAM ($80-$FF)
            // are battery-backed: a reset keeps them, as on the HX-20.
            for (k = 0; k < 8; k = k + 1) begin
                key_matrix[k] = 10'h000;
            end
            // Default DIP charset bits (US) when host keyboard matrix is not active.
            key_matrix[0][9] = 1'b1;
            key_matrix[1][9] = 1'b1;
            key_matrix[2][9] = 1'b1;
            low_io[7'h14] <= 8'h40;
            low_io[7'h02] <= 8'hF8;
            low_io[7'h08] <= 8'h00;
            low_io[7'h0B] <= 8'hFF;
            low_io[7'h0C] <= 8'hFF;
            low_io1[7'h14] <= 8'h40;
            low_io1[7'h02] <= 8'h00;
            low_io1[7'h08] <= 8'h00;
            low_io1[7'h0B] <= 8'hFF;
            low_io1[7'h0C] <= 8'hFF;
            slv_prn_ts_in <= 1'b1;
            slv_prn_rs_in <= 1'b1;
            slv_prn_pulse_ctr <= 9'd0;
            slv_prn_head_pos <= 8'd0;
            slv_cas_in <= 1'b0;
            slv_rs232_in <= 1'b1;
            for (c = 0; c < 6; c = c + 1) begin
                lcd_ptr[c] = 7'd0;
                lcd_cmd64_seen[c] = 1'b0;
                lcd_cmd63_seen[c] = 1'b0;
                lcd_direct_col[c] = 6'd0;
                lcd_direct_row_base[c] = 4'd0;
                lcd_direct_pending[c] = 1'b0;
            end
        end else begin
            // Battery-backed RAM file restore (CPUs held meanwhile).
            if (bk_we && bk_addr >= 15'h0040 && bk_addr < 15'h004E)
                clock_regs[bk_addr[3:0]] <= bk_wdata;

                if (cpu_bus_ce) begin
                // The HD6301 timers live in the CPU cores (hd6301_timer) and
                // count real E cycles. Their output compare pins drive P21.
                if (tout0_strobe) low_io[16'h0003][1] <= tout0;
                if (tout1_strobe) low_io1[16'h0003][1] <= tout1;
            // Tape deck: request the next WAV sample per elapsed slave E
            // cycle while the motor runs (the E clock keeps running while the
            // slave sleeps).
            if (e_bus_ce) begin : tape_deck_block
                reg [20:0] tape_acc_n;
                tape_acc_n = tape_acc + {4'd0, tape_rate};
                slave_cycles <= slave_cycles + 16'd1;
                // tape_step toggles once per sample to consume.
                if (tape_inserted && tape_motor) begin
                    if (tape_acc_n >= 21'd614400) begin
                        tape_acc  <= tape_acc_n - 21'd614400;
                        tape_step <= ~tape_step;
                    end else begin
                        tape_acc <= tape_acc_n;
                    end
                end
            end
            if (cpu_bus_ce) begin
                // Master P15: the keyboard interrupt line (low = request).
                low_io[16'h0002][5] <= ~irq_key;
                // Slave cassette input (P32/ICP1): the CAS1 deck's signal; low when
                // no tape plays (the deck's 'inserted' is only high while playing).
                // Printer timing/reset inputs on P17/P16 follow below.
                slv_cas_in <= tape_inserted & tape_level;
                // The secondary cassette ROM uses P20 ($03 bit0) for the
                // post-header sampled-data reader, while ICP1 sees the same
                // waveform through P32 above.
                slv_rs232_in <= 1'b1;
                if (!t2_bus_ce) begin
                    // printer timing counts the 1.2288 MHz time base
                end else if (low_io1[16'h0002][4] == 1'b0) begin
                    if (slv_prn_pulse_ctr == 9'd367) begin
                        slv_prn_pulse_ctr <= 9'd0;
                        slv_prn_ts_in <= ~slv_prn_ts_in;
                        slv_prn_rs_in <= (slv_prn_head_pos < 8'd72);
                        if (slv_prn_head_pos == 8'd251) begin
                            slv_prn_head_pos <= 8'd0;
                        end else begin
                            slv_prn_head_pos <= slv_prn_head_pos + 8'd1;
                        end
                    end else begin
                        slv_prn_pulse_ctr <= slv_prn_pulse_ctr + 9'd1;
                    end
                end else begin
                    slv_prn_pulse_ctr <= 9'd0;
                    slv_prn_ts_in <= 1'b1;
                    slv_prn_rs_in <= 1'b1;
                    slv_prn_head_pos <= 8'd0;
                end
            end
            krtn_lo_in <= krtn_matrix[7:0];
            krtn_hi_in <= krtn_matrix[9:8];
            // Model serial clock gate as read-cycle activity indicator.
            if (cpu_bus_ce) begin
                // Hex20-compatible LCD serial read stream on 0x0028 bit7.
                // Reads from 0x002A clock the serial transfer; after four setup
                // clocks, BUSY/SO exposes the selected LCD byte from bit7..bit0.
                if (lcd_serial_cycles_left != 14'd0) begin
                    if (lcd_clock_tick >= 4'd5 && lcd_clock_tick <= 4'd12) begin
                        busy_so_in <= lcd_cpu_q[4'd12 - lcd_clock_tick];
                    end else begin
                        busy_so_in <= 1'b1;
                    end
                    if (t2_bus_ce) lcd_serial_cycles_left <= lcd_serial_cycles_left - 14'd1;
                end else begin
                    busy_so_in <= 1'b1;
                end
            end
            // Each read bus cycle of $2A clocks the serial transfer once.
            if (e_bus_ce && ((rw0 && addr0 == 16'h002A) || (rw1 && addr1 == 16'h002A))) begin
                lcd_clock_tick <= lcd_clock_tick + 4'd1;
            end

            // CPU0 has priority when both CPUs write the same shared RAM address.
            if (e_bus_ce && !rw0) begin
                if (addr0 < 16'h0080) begin
                    // Input-only registers are ignored on write.
                    if (addr0 == 16'h0020) begin
                        ksc_out <= data_in0;
                    end else if (addr0 == 16'h0026) begin
                        control_26 <= data_in0;
                        lcd_cd <= data_in0[3];
                        lcd_chip_sel <= data_in0[2:0];
                    end else if (addr0 == 16'h002A || addr0 == 16'h002B) begin
                        // Keep the LCD data latch byte in low I/O space.
                        low_io[addr0[5:0]] <= data_in0;
                    end else if (addr0 != 16'h0022 && addr0 != 16'h0028 && addr0 != 16'h002A && addr0 != 16'h002B) begin
                        if (addr0 >= 16'h0040 && addr0 <= 16'h004D) begin
                            clock_regs[addr0[3:0]] <= data_in0;
                        end else if (addr0 == 16'h0002) begin
                            // HD6301 port writes are filtered by DDR masks.
                            low_io[16'h0002] <= (low_io[16'h0002] & ~low_io[16'h0000]) | data_in0;
                        end else if (addr0 == 16'h0003) begin
                            low_io[16'h0003] <= (low_io[16'h0003] & ~low_io[16'h0001]) | data_in0;
                        end else if (addr0 == 16'h0006) begin
                            low_io[16'h0006] <= (low_io[16'h0006] & ~low_io[16'h0004]) | data_in0;
                        end else if (addr0 == 16'h0007) begin
                            low_io[16'h0007] <= (low_io[16'h0007] & ~low_io[16'h0005]) | data_in0;
                        end else if (addr0 < 16'h0040) begin
                            low_io[addr0[5:0]] <= data_in0;
                        end
                    end
                end
            end

            if (e_bus_ce && !rw1) begin
                if (addr1 < 16'h0080) begin
                    if (addr1 == 16'h0002) begin
                        low_io1[16'h0002] <= (low_io1[16'h0002] & ~low_io1[16'h0000]) | data_in1;
                    end else if (addr1 == 16'h0003) begin
                        low_io1[16'h0003] <= (low_io1[16'h0003] & ~low_io1[16'h0001]) | data_in1;
                    end else if (addr1 == 16'h0006) begin
                        low_io1[16'h0006] <= (low_io1[16'h0006] & ~low_io1[16'h0004]) | data_in1;
                    end else if (addr1 == 16'h0007) begin
                        low_io1[16'h0007] <= (low_io1[16'h0007] & ~low_io1[16'h0005]) | data_in1;
                    end else if (addr1 < 16'h0020) begin
                        low_io1[addr1[4:0]] <= data_in1;
                    end
                end
            end

            lcd_w_en <= 1'b0;
            // Pixel set/clear read-modify-write, two clocks after the command
            // (LCD bytes are separate CPU stores, far further apart).
            if (lcd_rmw_go) begin
                lcd_rmw_go <= 1'b0;
                lcd_rmw_wr <= 1'b1;
            end
            if (lcd_rmw_wr) begin
                reg [7:0] rmw_v;
                rmw_v = lcd_cpu_q;
                rmw_v[lcd_rmw_bit] = lcd_rmw_set;
                lcd_w_en   <= 1'b1;
                lcd_w_addr <= lcd_rmw_addr;
                lcd_w_data <= rmw_v;
                lcd_shadow_valid <= 1'b1;
                lcd_rmw_wr <= 1'b0;
            end
            // LCD handling aligned with the working C reference (hex20):
            // each write to 0x002A is an immediate command/data byte.
            // Reads to 0x002A/0x002B are kept as idle-high bus behavior.
            begin
                reg       lcd_do;
                reg [7:0] lcd_byte;
                reg       lcd_from_cpu0;
                reg       lcd_from_cpu1;
                integer chip_idx;
                reg [7:0] cmdv;
                reg [7:0] datv;
                reg [6:0] addr_ptr;
                reg [6:0] pixel_ptr;
                reg [3:0] pixel_row;
                reg [4:0] pixel_row_sum;
                lcd_do = 1'b0;
                lcd_byte = 8'h00;
                lcd_from_cpu0 = (e_bus_ce && !rw0 && addr0 == 16'h002A);
                lcd_from_cpu1 = (e_bus_ce && !rw1 && addr1 == 16'h002A);

                // Use deterministic arbitration when both CPUs hit LCDIF (0x002A)
                // in the same cycle. Match shared RAM policy: CPU0 wins.
                if (lcd_from_cpu0) begin
                    lcd_do = 1'b1;
                    lcd_byte = data_in0;
                end
                if (!lcd_from_cpu0 && lcd_from_cpu1) begin
                    lcd_do = 1'b1;
                    lcd_byte = data_in1;
                end
                if (lcd_do && lcd_chip_sel >= 3'd1 && lcd_chip_sel <= 3'd6) begin
                    chip_idx = {29'd0, lcd_chip_sel} - 32'd1;
                    if (lcd_cd) begin
                        cmdv = lcd_byte;
                        // 0x64/0x63 arm "next byte is DDRAM address" (write/read).
                        if (cmdv == 8'h64) begin
                            lcd_cmd64_seen[chip_idx] <= 1'b1;
                            lcd_cmd63_seen[chip_idx] <= 1'b0;
                        end else if (cmdv == 8'h63) begin
                            lcd_cmd63_seen[chip_idx] <= 1'b1;
                            lcd_cmd64_seen[chip_idx] <= 1'b0;
                        end else if (lcd_cmd64_seen[chip_idx] || lcd_cmd63_seen[chip_idx]) begin
                            addr_ptr = lcd_ptr[chip_idx];
                            if (cmdv >= 8'h80 && cmdv <= 8'hA7) begin
                                addr_ptr = cmdv[6:0];
                                lcd_ptr[chip_idx] <= cmdv[6:0];
                            end else if (cmdv >= 8'hC0 && cmdv <= 8'hE7) begin
                                addr_ptr = cmdv[6:0];
                                lcd_ptr[chip_idx] <= cmdv[6:0];
                            end
                            if (lcd_cmd63_seen[chip_idx]) begin
                                lcd_serial_cycles_left <= 14'd10000;
                                lcd_serial_chip <= chip_idx[2:0];
                                lcd_serial_ptr <= addr_ptr;
                                lcd_clock_tick <= 4'd0;
                            end
                            lcd_cmd64_seen[chip_idx] <= 1'b0;
                            lcd_cmd63_seen[chip_idx] <= 1'b0;
                        end else if (lcd_direct_pending[chip_idx]) begin
                            pixel_row = lcd_direct_row_base[chip_idx];
                            if (cmdv >= 8'h40 && cmdv <= 8'h5C) begin
                                pixel_row_sum = {1'b0, lcd_direct_row_base[chip_idx]} + {2'b00, cmdv[4:2]};
                                pixel_row = pixel_row_sum[3:0];
                                pixel_ptr = {1'b0, lcd_direct_col[chip_idx][5:0]};
                                if (pixel_row[3]) pixel_ptr = pixel_ptr + 7'd64;
                                lcd_rmw_go   <= 1'b1;
                                lcd_rmw_addr <= {chip_idx[2:0], pixel_ptr};
                                lcd_rmw_bit  <= pixel_row[2:0];
                                lcd_rmw_set  <= 1'b1;
                            end else if (cmdv >= 8'h20 && cmdv <= 8'h3C) begin
                                pixel_row_sum = {1'b0, lcd_direct_row_base[chip_idx]} + {2'b00, cmdv[4:2]};
                                pixel_row = pixel_row_sum[3:0];
                                pixel_ptr = {1'b0, lcd_direct_col[chip_idx][5:0]};
                                if (pixel_row[3]) pixel_ptr = pixel_ptr + 7'd64;
                                lcd_rmw_go   <= 1'b1;
                                lcd_rmw_addr <= {chip_idx[2:0], pixel_ptr};
                                lcd_rmw_bit  <= pixel_row[2:0];
                                lcd_rmw_set  <= 1'b0;
                            end
                            lcd_direct_pending[chip_idx] <= 1'b0;
                        end else if (cmdv >= 8'h80 && cmdv <= 8'hA7) begin
                            lcd_direct_col[chip_idx] <= cmdv[5:0];
                            lcd_direct_row_base[chip_idx] <= 4'd0;
                            lcd_direct_pending[chip_idx] <= 1'b1;
                        end else if (cmdv >= 8'hC0 && cmdv <= 8'hE7) begin
                            lcd_direct_col[chip_idx] <= cmdv[5:0];
                            lcd_direct_row_base[chip_idx] <= 4'd8;
                            lcd_direct_pending[chip_idx] <= 1'b1;
                        end
                    end else begin
                        datv = lcd_byte;
                        lcd_w_en   <= 1'b1;
                        lcd_w_addr <= {chip_idx[2:0], lcd_ptr[chip_idx]};
                        lcd_w_data <= datv;
                        lcd_shadow_valid <= 1'b1;
                        lcd_ptr[chip_idx] <= lcd_ptr[chip_idx] + 7'd1;
                    end
                end
            end
            end

        end
    end

endmodule
