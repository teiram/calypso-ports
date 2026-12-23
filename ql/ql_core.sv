//
// ql_core.sv - Sinclair QL for the MiST family, everything but the pins of the board
//
// From QL.sv of the MiSTer core (Till Harbaum, Sorgelig, Marcel Kilgus, Daniele Terdina,
// Jamie). What changes here:
//   - every memory is in the SDRAM: RAM, screen, ROMs and microdrive images
//   - Trump Card: ROM, paging latches, WD1772 and three drives (trump_fdc.sv)
//   - OS card of QICT: 1 KB of RAM over the vectors, for CP/M-68K
//   - two microdrives
//
// Calypso: SDRAM addresses for a chip of 8 MB
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.
//
module ql_core
(
	input             clk,            // 84 MHz
	input             clk_cap,        // clk + 7.5 ns
	input             pll_locked,
	input             reset_in,

	inout      [15:0] SDRAM_DQ,
	output     [12:0] SDRAM_A,
	output            SDRAM_DQMH,
	output            SDRAM_DQML,
	output      [1:0] SDRAM_BA,
	output            SDRAM_nCS,
	output            SDRAM_nWE,
	output            SDRAM_nRAS,
	output            SDRAM_nCAS,

	// options
	input       [1:0] opt_speed,      // QL, 16, 21, 42 MHz
	input       [1:0] opt_ram,        // 896K, 640K, 128K, 4096K (Gold Card)
	input             opt_ntsc,
	input             opt_trump_off,
	input             opt_oscard,
	input             opt_wprot,
	input             opt_qs_off,
	input             opt_qs_2mhz,
	input             mdv_reverse,
	input             mdv_eject,

	// files, 16 bits, first byte in [7:0]
	input             ioctl_download,
	input       [7:0] ioctl_index,
	input             ioctl_wr,
	input      [24:0] ioctl_addr,
	input      [15:0] ioctl_dout,

	// SD images: 0 QL-SD (or the card itself), 1-3 floppies
	input       [3:0] img_mounted,
	input      [63:0] img_size,
	output     [31:0] sd_lba,
	output      [3:0] sd_rd,
	output      [3:0] sd_wr,
	input             sd_ack,
	input             sd_ack_conf,
	output            sd_conf,
	output            sd_sdhc,
	input       [8:0] sd_buff_addr,
	input       [7:0] sd_buff_dout,
	output      [7:0] sd_buff_din,
	input             sd_buff_wr,

	input      [10:0] ps2_key,
	input      [24:0] ps2_mouse,
	input       [4:0] joy0,
	input       [4:0] joy1,
	input      [63:0] rtc,

	output            video_r,
	output            video_g,
	output            video_b,
	output            video_hs,
	output            video_vs,
	output            video_hb,
	output            video_vb,
	output            audio,
	output            qs_active,
	output      [7:0] ay_a, ay_b, ay_c,
	output            led
);

// ---------------------------------------------------------------- clock enables
// The enables of the CPU are at least 5 clocks apart at the speed of the QL, and 2 at 16
// and 21 MHz: the .sdc counts on 2.
reg [16:0] fract;
always @(posedge clk) case (opt_speed)
	2'd0:    fract <= 17'd11702;       // 7.5 MHz x 2
	2'd1:    fract <= 17'd24966;       // 16 MHz x 2
	default: fract <= 17'd32768;       // 21 MHz x 2
endcase

reg        ce_p = 1'b0, ce_n = 1'b0, pol = 1'b0, ce_131k = 1'b0, ce_vid = 1'b0;
reg        ce_sd = 1'b0, ce_11m = 1'b0;
reg [15:0] cnt_bus = 16'd0, cnt_sd = 16'd0, cnt_11m = 16'd0;
reg  [9:0] div131k = 10'd0;
reg  [2:0] div_vid = 3'd0;
wire [16:0] nxt_bus = {1'b0, cnt_bus} + fract;
always @(posedge clk) begin
	cnt_bus <= nxt_bus[15:0];
	ce_p    <= nxt_bus[16] && !pol;
	ce_n    <= nxt_bus[16] &&  pol;
	if (nxt_bus[16]) pol <= ~pol;

	div131k <= (div131k == 10'd639) ? 10'd0 : div131k + 10'd1;
	ce_131k <= (div131k == 10'd0);
	div_vid <= div_vid + 3'd1;                     // 10.5 MHz
	ce_vid  <= (div_vid == 3'd0);
	{ce_sd,  cnt_sd}  <= {1'b0, cnt_sd}  + 17'd19505;
	{ce_11m, cnt_11m} <= {1'b0, cnt_11m} + 17'd8582;
end

// ---------------------------------------------------------------- files
// QL.ROM (index 0) is the OS, QL.R01 the ROM of the Trump Card and QL.R02 the one of the
// MiSTer Gold Card: the firmware sends them with index 1 and 2, or 1 and 2 in bits 7:6 the
// older ones. The menu uses 1 and 2 for them too, 3 and 4 for the microdrives and 5 for the OS.
wire [5:0] fidx    = ioctl_index[5:0];
wire [1:0] fpart   = ioctl_index[7:6];
wire       f_os    = (fidx == 6'd5) || (fidx == 6'd0 && fpart == 2'd0);
wire       f_trump = (fidx == 6'd1) || (fidx == 6'd0 && fpart == 2'd1);
wire       f_gc    = (fidx == 6'd2) || (fidx == 6'd0 && fpart == 2'd2);
wire       f_mdv1  = (fidx == 6'd3);
wire       f_mdv2  = (fidx == 6'd4);
wire       f_qs    = (fidx == 6'd6);
wire       f_rom   = f_os || f_trump || f_gc || f_qs;

reg os_loaded = 1'b0, os_ext = 1'b0, trump_loaded = 1'b0, gc_loaded = 1'b0, qs_loaded = 1'b0;
always @(posedge clk) if (ioctl_wr) begin
	if (f_os) begin
		os_loaded <= 1'b1;
		if (ioctl_addr == 25'd0)      os_ext <= 1'b0;
		if (ioctl_addr == 25'h00C000) os_ext <= 1'b1;   // there is a ROM in the ROM port
	end
	if (f_trump) trump_loaded <= 1'b1;
	if (f_qs)    qs_loaded    <= 1'b1;
	// a QL.ROM of 96 KB brings the ROM of the Trump Card after the first 64 KB
	if (f_os && ioctl_addr == 25'h010000) trump_loaded <= 1'b1;
	if (f_gc)    gc_loaded    <= 1'b1;
end

// ---------------------------------------------------------------- reset
wire sdram_ready;
reg [11:0] reset_cnt = 12'hfff;
reg        reset = 1'b1;
always @(posedge clk) begin
	if (reset_in || !pll_locked || !sdram_ready || !os_loaded || (ioctl_download && f_rom))
		reset_cnt <= 12'hfff;
	else if (ce_p && reset_cnt != 12'd0)
		reset_cnt <= reset_cnt - 12'd1;
	reset <= (reset_cnt != 12'd0);
end

reg ram_128, ram_512, ram_768, ram_4m, gc_en, tc_en, os_en, note_en, qs_en;
wire qs_on = qs_loaded && !opt_qs_off && !(opt_ram == 2'd3 && gc_loaded);
wire tc_on = trump_loaded && !opt_trump_off;       // the card always brings its RAM
always @(posedge clk) if (reset) begin
	qs_en   <= qs_on;
	// the QSound is at $C0000: the RAM ends there, 640K
	ram_512 <= (opt_ram == 2'd1) || (qs_on && (opt_ram != 2'd2 || tc_on));
	ram_128 <= (opt_ram == 2'd2) && !tc_on;
	ram_768 <= !qs_on && ((opt_ram == 2'd0) || (opt_ram == 2'd2 && tc_on) || (opt_ram == 2'd3 && !gc_loaded));
	ram_4m  <= (opt_ram == 2'd3) && gc_loaded;
	gc_en   <= (opt_ram == 2'd3) && gc_loaded;
	tc_en   <= trump_loaded && !opt_trump_off && !(opt_ram == 2'd3 && gc_loaded);
	note_en <= !trump_loaded && !opt_trump_off && !(opt_ram == 2'd3 && gc_loaded);
	os_en   <= opt_oscard && !(opt_ram == 2'd3 && gc_loaded);
end

// ---------------------------------------------------------------- CPU
wire [23:1] cpu_a16;
wire [15:0] cpu_dout;
wire        cpu_as_n, cpu_uds_n, cpu_lds_n, cpu_rw;
wire  [2:0] cpu_fc;
wire  [1:0] cpu_ipl;
wire        cpu_as  = !cpu_as_n;
wire        cpu_uds = !cpu_uds_n;
wire        cpu_lds = !cpu_lds_n;
wire        iack    = &cpu_fc;
reg  [15:0] cpu_din;
reg         cpu_dtack = 1'b0;

fx68k fx68k
(
	.clk      ( clk         ),
	.HALTn    ( 1'b1        ),
	.extReset ( reset       ),
	.pwrUp    ( reset       ),
	.enPhi1   ( ce_p        ),
	.enPhi2   ( ce_n        ),
	.eRWn     ( cpu_rw      ),
	.ASn      ( cpu_as_n    ),
	.UDSn     ( cpu_uds_n   ),
	.LDSn     ( cpu_lds_n   ),
	.E        (             ),
	.VMAn     (             ),
	.FC0      ( cpu_fc[0]   ),
	.FC1      ( cpu_fc[1]   ),
	.FC2      ( cpu_fc[2]   ),
	.oRESETn  (             ),
	.oHALTEDn (             ),
	.BGn      (             ),
	.DTACKn   ( ~cpu_dtack  ),
	.VPAn     ( ~iack       ),
	.BERRn    ( 1'b1        ),
	.BRn      ( 1'b1        ),
	.BGACKn   ( 1'b1        ),
	.IPL0n    ( cpu_ipl[0]  ),
	.IPL1n    ( cpu_ipl[1]  ),
	.IPL2n    ( cpu_ipl[0]  ),         // 0 and 2 are the same pin in the 68008
	.iEdb     ( cpu_din     ),
	.oEdb     ( cpu_dout    ),
	.eab      ( cpu_a16     )
);

// the 20 bits of the 68008, or 18 with the 128K QL alone, with no card
wire [23:0] a_mask = gc_en ? 24'h7FFFFF : (ram_128 && !tc_en && !qs_en) ? 24'h03FFFF : 24'h0FFFFF;
wire [23:0] a = {cpu_a16, !cpu_uds && cpu_lds} & a_mask;

// The address is stable at least one phase before AS, and the data before the strobes of
// a write. These registers are the only ones that see the control lines at once.
reg act_rd = 1'b0, act_wr = 1'b0, act_was = 1'b0, act_d = 1'b0, act_r2 = 1'b0;
reg [1:0] act_ds;
always @(posedge clk) begin
	act_rd  <= cpu_as &&  cpu_rw && (cpu_uds || cpu_lds) && !iack;
	act_wr  <= cpu_as && !cpu_rw && (cpu_uds || cpu_lds);
	act_was <= cpu_as && !cpu_rw;
	act_ds  <= {cpu_uds, cpu_lds};
	act_d   <= act_rd || act_wr;
	act_r2  <= act_rd || act_was;
end
wire act    = act_rd || act_wr;
wire stb    = act && !act_d;
wire rd_stb = stb && act_rd;
wire wr_stb = stb && act_wr;

// ---------------------------------------------------------------- address decoding
wire a_rom    = (a[23:16] == 8'h00);                      // $00000-$0FFFF
wire a_ext    = a_rom && (&a[15:14]);                     // $0C000-$0FFFF, ROM port
wire a_osrom  = a_rom && !a_ext;
wire a_qlio   = (a[23:14] == 10'h006);                    // $18000-$1BFFF
wire a_bram   = (a[23:17] == 7'h01);                      // $20000-$3FFFF
wire a_xram   = (ram_512 && !(|a[23:20]) && (^a[19:18])) ||
                (ram_768 && !(|a[23:20]) && (|a[19:18])) ||
                (ram_4m  && !(|a[23:22]) && (|a[21:18]));

// Gold Card, as in the MiSTer core
reg  shadow = 1'b0;
wire a_gcio   = gc_en && (a[23:8]  == 16'h01C0);
wire a_gcram1 = gc_en && (a[23:15] == 9'h002);            // $10000-$17FFF
wire a_gcram2 = gc_en && (a[23:14] == 10'h007) && !a_gcio;// $1C100-$1FFFF
wire a_gcboot = gc_en && !shadow && (a[23:16] == 8'h04);  // copy of the boot ROM
wire a_gcos   = gc_en && (a[23:16] == 8'h40);             // copy of the OS

// Trump Card
reg  p13 = 1'b1, p16 = 1'b1;
wire a_tcrom  = tc_en && (a[23:15] == 9'h002);            // $10000-$17FFF
wire a_tcwin  = tc_en && !p13 && (a[23:15] == 9'h018);    // $C0000-$C7FFF

// QSound, 16 KB: ROM and registers
// The JS ROMs look for cards from $C0000 on, one in each 16 KB, and there they find the Trump
// Card first: its window takes 32 KB. For them the QSound is at $C8000 too, the next free place.
// Minerva finds the Trump Card at $10000 and does not use the window. The registers take writes
// at $C2000 even with the window open, for the programs that count on that address
reg  qs_c8 = 1'b0;
always @(posedge clk)
	if (reset) qs_c8 <= 1'b0;
	else if (rd_stb && a_tcwin) qs_c8 <= 1'b1;
wire a_qs     = qs_en && (a[23:14] == 10'h030 || (qs_c8 && a[23:14] == 10'h032));
wire a_qsrom  = a_qs && !a[13] && !a_tcwin;
wire a_qsio   = a_qs &&  a[13];

// Without its ROM, a header with nothing but a name is there: the OS writes it when it starts
wire a_note   = note_en && (a[23:15] == 9'h002);
reg  [15:0] note_q;
always @(posedge clk) case (a[14:1])
	14'd0:  note_q <= 16'h4AFB;  14'd1:  note_q <= 16'h0001;
	14'd2:  note_q <= 16'h0000;  14'd3:  note_q <= 16'h0000;
	14'd4:  note_q <= 16'd31;
	14'd5:  note_q <= "No";  14'd6:  note_q <= " f";  14'd7:  note_q <= "lo";
	14'd8:  note_q <= "pp";  14'd9:  note_q <= "ie";  14'd10: note_q <= "s:";
	14'd11: note_q <= " Q";  14'd12: note_q <= "L.";  14'd13: note_q <= "R0";
	14'd14: note_q <= "1 ";  14'd15: note_q <= "is";  14'd16: note_q <= " m";
	14'd17: note_q <= "is";  14'd18: note_q <= "si";  14'd19: note_q <= "ng";
	14'd20: note_q <= 16'h0A00;
	default: note_q <= 16'hFFFF;
endcase
wire a_tcio   = tc_en && (a[23:14] == 10'h007);           // $1C000-$1FFFF

// OS card of QICT
reg  os_latch = 1'b0;
wire a_low    = os_en && (a[23:10] == 14'd0);

// QL-SD: a real card or an image. It is in the ROM port, but not in the Gold Card boot
wire qlsd_en  = os_ext && a_rom && (!gc_en || shadow);
wire qlsd_sel = qlsd_en && (a[15:5] == 11'h7F7 || a[15:8] == 8'hFF);
wire qlsd_rd  = qlsd_en && (a[15:0] == 16'hFEE4);

// The copy of the OS in the RAM of the Gold Card
always @(posedge clk)
	if (reset) shadow <= 1'b0;
	else if (wr_stb && a_gcio && act_ds == 2'b10) begin
		if (a[7:0] == 8'h60) shadow <= 1'b1;
		if (a[7:0] == 8'h64) shadow <= 1'b0;
	end

// The paging latches of the Trump Card (GAL 1): the first look at the ROM port shows its ROM
// at $C0000 too, where the JS ROMs look for it, until it is used at its place
always @(posedge clk)
	if (reset) begin
		p13 <= 1'b1;
		p16 <= 1'b1;
	end else if (stb && tc_en) begin
		if (a_tcrom) begin
			p13 <= 1'b1;
			if (!a[14]) p16 <= 1'b0;
		end else if (a_ext && p16) p13 <= 1'b0;
	end

// The latch of the OS card changes with each write to $3FE
always @(posedge clk)
	if (reset) os_latch <= 1'b0;
	else if (wr_stb && a_low && act_ds[1] && a[9:1] == 9'h1FF) os_latch <= ~os_latch;

// where each thing is in the SDRAM (words): RAM in banks 0 and 1, ROMs in 2, microdrives in 3
localparam [1:0] R_OS = 2'd0, R_TC = 2'd1, R_GC = 2'd2, R_QS = 2'd3;
wire ram_sel  = (a_bram || a_xram || a_gcram1 || a_gcram2) && !a_tcwin;
wire low_rd   = a_low && os_latch;
wire gc_first = a_gcboot || (a_rom && gc_en && !shadow);
wire rom_ok   = a_tcrom || a_tcwin || gc_first || a_gcos || a_osrom || (a_ext && os_ext) || a_qsrom;
wire ram_rd   = (ram_sel && !a_gcboot) || low_rd || (gc_en && shadow && a_osrom);
wire ram_wr   = ram_sel || a_low  || (gc_en && !shadow && a_osrom);
wire [1:0] rom_sel = (a_tcrom || a_tcwin) ? R_TC : a_qsrom ? R_QS : gc_first ? R_GC : R_OS;
wire sd_rsel  = (ram_rd || rom_ok) && !a_qlio;
wire [21:0] sd_a = (act_was || ram_rd) ? {1'b0, a[21:1]} : {2'b10, 3'd0, rom_sel, a[15:13] & {3{!a_qsrom}}, a[12:1]};

wire [15:0] sd_q;
wire        sd_dtack;

// ---------------------------------------------------------------- data for the CPU
wire [15:0] zx8302_q, fdc_q, qs_q;
wire  [7:0] qimi_q, qlsd_q;
wire        qlsd_dtack;
wire        zx8302_sel = a_qlio && !a[6];
wire        qimi_sel   = a_qlio && (&a[13:8]);

wire ram_delay;
always @(posedge clk) begin
	cpu_din <= a_qlio  ? (qimi_sel ? {qimi_q, qimi_q} : zx8302_sel ? zx8302_q : 16'h0000) :
	           a_tcio  ? fdc_q :
	           (a_qsio && !a_tcwin) ? qs_q :
	           a_note  ? note_q :
	           qlsd_rd ? {qlsd_q, qlsd_q} :
	           sd_rsel ? sd_q : 16'hffff;

	// rd and wr last a clock more than AS: cpu_as clears DTACK at once
	cpu_dtack <= cpu_as && !ram_delay && (
	             (qlsd_sel && act_rd)                      ? qlsd_dtack && sd_dtack :
	             ((act_rd && sd_rsel) || (act_was && ram_wr)) ? sd_dtack :
	                                                         (act_rd || act_was) && act_r2);
end

// ---------------------------------------------------------------- QL timing
// Only the ZX8301 makes the CPU wait: the screen and the 128K are behind it, and so is the
// I/O. The ROMs and the memory of the cards run without waits
ql_timing ql_timing
(
	.clk_sys         ( clk                 ),
	.reset           ( reset               ),
	.enable          ( opt_speed == 2'd0   ),
	.ce_bus_p        ( ce_p                ),
	.VBlank          ( video_vb            ),
	.cpu_uds         ( cpu_uds             ),
	.cpu_lds         ( cpu_lds             ),
	.cpu_rw          ( cpu_rw              ),
	.cpu_rom         ( !(a_bram || a_qlio) ),
	.ram_delay_dtack ( ram_delay           )
);

// ---------------------------------------------------------------- SDRAM
wire [14:0] video_a;
reg  [14:0] video_a_d = 15'd0;
reg         vid_req = 1'b0;
wire [15:0] video_d;
always @(posedge clk) begin
	video_a_d <= video_a;
	if (video_a != video_a_d) vid_req <= ~vid_req;
end

// files and microdrives share a port
reg         aux_req = 1'b0, aux_we = 1'b0;
reg  [21:0] aux_a;
reg  [15:0] aux_d;
wire        aux_ack;
wire [15:0] aux_q;
reg         dl_pend = 1'b0;
reg  [21:0] dl_a;
reg  [15:0] dl_d;
wire [16:0] mdv1_a, mdv2_a;
wire        mdv1_req, mdv2_req;
reg         mdv1_ack = 1'b0, mdv2_ack = 1'b0;
reg   [1:0] aux_who = 2'd0;
reg  [15:0] mdv1_q, mdv2_q;
always @(posedge clk) begin
	if (ioctl_wr && (f_rom ? (ioctl_addr[24:16] == 9'd0 || (f_os && ioctl_addr[24:15] == 10'd2)) : ((f_mdv1 || f_mdv2) && ioctl_addr[24:18] == 7'd0))) begin
		dl_pend <= 1'b1;
		dl_d    <= {ioctl_dout[7:0], ioctl_dout[15:8]};
		dl_a    <= f_rom ? {2'b10, 3'd0, (f_trump || ioctl_addr[16]) ? R_TC : f_gc ? R_GC : f_qs ? R_QS : R_OS, ioctl_addr[15:1]} :
		                   {2'b11, 2'd0, f_mdv2, ioctl_addr[17:1]};
	end
	if (!sdram_ready) begin
		aux_who <= 2'd0;
	end else if (aux_req == aux_ack) begin
		if (aux_who == 2'd1) mdv1_q <= aux_q;
		if (aux_who == 2'd2) mdv2_q <= aux_q;
		aux_who <= 2'd0;
		if (aux_who == 2'd0) begin
			if (dl_pend) begin
				aux_a   <= dl_a;
				aux_d   <= dl_d;
				aux_we  <= 1'b1;
				aux_req <= ~aux_req;
				dl_pend <= 1'b0;
				aux_who <= 2'd3;
			end else if (mdv1_req != mdv1_ack) begin
				aux_a    <= {2'b11, 3'd0, mdv1_a};
				aux_we   <= 1'b0;
				aux_req  <= ~aux_req;
				mdv1_ack <= mdv1_req;
				aux_who  <= 2'd1;
			end else if (mdv2_req != mdv2_ack) begin
				aux_a    <= {2'b11, 3'd1, mdv2_a};
				aux_we   <= 1'b0;
				aux_req  <= ~aux_req;
				mdv2_ack <= mdv2_req;
				aux_who  <= 2'd2;
			end
		end
	end
end

sdram_ql sdram
(
	.SDRAM_DQ   ( SDRAM_DQ    ),
	.SDRAM_A    ( SDRAM_A     ),
	.SDRAM_DQMH ( SDRAM_DQMH  ),
	.SDRAM_DQML ( SDRAM_DQML  ),
	.SDRAM_BA   ( SDRAM_BA    ),
	.SDRAM_nCS  ( SDRAM_nCS   ),
	.SDRAM_nWE  ( SDRAM_nWE   ),
	.SDRAM_nRAS ( SDRAM_nRAS  ),
	.SDRAM_nCAS ( SDRAM_nCAS  ),
	.init       ( !pll_locked ),
	.clk        ( clk         ),
	.clk_cap    ( clk_cap     ),
	.refresh    ( ce_131k     ),
	.ready      ( sdram_ready ),
	.cpu_a      ( sd_a        ),
	.cpu_d      ( cpu_dout    ),
	.cpu_rd     ( act_rd  && sd_rsel  ),
	.cpu_wr     ( act_was && ram_wr   ),
	.cpu_ds     ( act_wr ? act_ds : 2'b00 ),
	.cpu_q      ( sd_q        ),
	.cpu_dtack  ( sd_dtack    ),
	.vid_a      ( {7'h02, video_a} ),        // $20000
	.vid_req    ( vid_req     ),
	.vid_q      ( video_d     ),
	.aux_a      ( aux_a       ),
	.aux_d      ( aux_d       ),
	.aux_we     ( aux_we      ),
	.aux_req    ( aux_req     ),
	.aux_ack    ( aux_ack     ),
	.aux_q      ( aux_q       )
);

// ---------------------------------------------------------------- ZX8301
reg [7:0] mc_stat = 8'd0;
always @(posedge clk)
	if (reset) mc_stat <= 8'd0;
	else if (wr_stb && a_qlio && a[6:5] == 2'b11 && a[1] && act_ds[0]) mc_stat <= cpu_dout[7:0];

zx8301 zx8301
(
	.reset   ( reset    ),
	.clk     ( clk      ),
	.ce      ( ce_vid   ),
	.ce_out  (          ),
	.ntsc    ( opt_ntsc ),
	.mc_stat ( mc_stat  ),
	.addr    ( video_a  ),
	.din     ( video_d  ),
	.hs      ( video_hs ),
	.vs      ( video_vs ),
	.r       ( video_r  ),
	.g       ( video_g  ),
	.b       ( video_b  ),
	.HBlank  ( video_hb ),
	.VBlank  ( video_vb )
);

// ---------------------------------------------------------------- ZX8302, IPC, microdrives
wire [32:0] rtc_secs;
rtc_ql rtc_ql ( .clk(clk), .reset(reset), .bcd(rtc), .secs(rtc_secs) );

wire qimi_irq, mdv_led;
zx8302_2mdv zx8302
(
	.reset        ( reset        ),
	.reset_mdv    ( mdv_eject    ),
	.clk          ( clk          ),
	.ce_11m       ( ce_11m       ),
	.xint         ( qimi_irq     ),
	.ipl          ( cpu_ipl      ),
	.led          ( mdv_led      ),
	.audio        ( audio        ),
	.cep          ( ce_p         ),
	.cen          ( ce_n         ),
	.ce_131k      ( ce_131k      ),
	.rtc_data     ( rtc_secs     ),
	.cpu_sel      ( zx8302_sel && act ),
	.cpu_wr       ( act_wr       ),
	.cpu_addr     ( {a[5], a[1]} ),
	.cpu_uds      ( act_ds[1]    ),
	.cpu_lds      ( act_ds[0]    ),
	.cpu_din      ( cpu_dout     ),
	.cpu_dout     ( zx8302_q     ),
	.js0          ( joy0         ),
	.js1          ( joy1         ),
	.ps2_key      ( ps2_key      ),
	.vs           ( video_vs     ),
	.mdv_reverse  ( mdv_reverse  ),
	.mdv_download ( {2{ioctl_download}} & {f_mdv2, f_mdv1} ),
	.mdv_dl_wr    ( ioctl_wr     ),
	.mdv_dl_addr  ( ioctl_addr[17:1] ),
	.mdv1_addr    ( mdv1_a       ),
	.mdv2_addr    ( mdv2_a       ),
	.mdv1_req     ( mdv1_req     ),
	.mdv2_req     ( mdv2_req     ),
	.mdv1_q       ( mdv1_q       ),
	.mdv2_q       ( mdv2_q       )
);

qimi qimi
(
	.reset     ( reset    ),
	.clk       ( clk      ),
	.cep       ( ce_p     ),
	.cen       ( ce_n     ),
	.cpu_sel   ( qimi_sel && act ),
	.cpu_addr  ( {a[5], a[1]} ),
	.cpu_data  ( qimi_q   ),
	.irq       ( qimi_irq ),
	.ps2_mouse ( ps2_mouse )
);

// ---------------------------------------------------------------- QL-SD
wire ql_sd_clk, ql_sd_mosi, ql_sd_miso, ql_sd_cs1;
qlromext qlromext
(
	.clk     ( clk        ),
	.ce_sd   ( ce_sd      ),
	.dtack   ( qlsd_dtack ),
	.romoel  ( !(qlsd_sel && act_rd) ),
	.a       ( a[15:0]    ),
	.d       ( qlsd_q     ),
	.sd_do   ( ql_sd_miso ),
	.sd_cs1l ( ql_sd_cs1  ),
	.sd_cs2l (            ),
	.sd_clk  ( ql_sd_clk  ),
	.sd_di   ( ql_sd_mosi ),
	.io1     (            ),
	.io2     ( 1'b0       ),
	.io3     (            ),
	.io4     (            )
);

wire [31:0] card_lba, fdc_lba;
wire        card_rd, card_wr;
wire  [2:0] fdc_rd, fdc_wr;
wire  [7:0] card_din, fdc_din;
wire        card_ack, fdc_ack;

sd_card sd_card
(
	.clk_sys      ( clk            ),
	.sd_lba       ( card_lba       ),
	.sd_rd        ( card_rd        ),
	.sd_wr        ( card_wr        ),
	.sd_ack       ( card_ack       ),
	.sd_ack_conf  ( sd_ack_conf    ),
	.sd_conf      ( sd_conf        ),
	.sd_sdhc      ( sd_sdhc        ),
	.img_mounted  ( img_mounted[0] ),
	.img_size     ( img_size       ),
	.sd_busy      (                ),
	.sd_buff_dout ( sd_buff_dout   ),
	.sd_buff_wr   ( sd_buff_wr     ),
	.sd_buff_din  ( card_din       ),
	.sd_buff_addr ( sd_buff_addr   ),
	.allow_sdhc   ( 1'b1           ),
	.sd_cs        ( ql_sd_cs1      ),
	.sd_sck       ( ql_sd_clk      ),
	.sd_sdi       ( ql_sd_mosi     ),
	.sd_sdo       ( ql_sd_miso     )
);

// ---------------------------------------------------------------- floppies
wire fdc_led;
trump_fdc trump_fdc
(
	.clk          ( clk              ),
	.reset        ( reset            ),
	.sel_fdc      ( a_tcio && !a[13] ),
	.sel_ctl      ( a_tcio &&  a[13] ),
	.rd_stb       ( rd_stb           ),
	.wr_stb       ( wr_stb           ),
	.a1           ( a[1]             ),
	.uds          ( act_ds[1]        ),
	.lds          ( act_ds[0]        ),
	.din          ( cpu_dout         ),
	.dout         ( fdc_q            ),
	.img_mounted  ( img_mounted[3:1] ),
	.img_size     ( img_size         ),
	.wprot        ( opt_wprot        ),
	.sd_lba       ( fdc_lba          ),
	.sd_rd        ( fdc_rd           ),
	.sd_wr        ( fdc_wr           ),
	.sd_ack       ( fdc_ack          ),
	.sd_buff_addr ( sd_buff_addr     ),
	.sd_buff_dout ( sd_buff_dout     ),
	.sd_buff_din  ( fdc_din          ),
	.sd_buff_wr   ( sd_buff_wr       ),
	.led          ( fdc_led          )
);

// The io controller serves one sector at a time: QL-SD and the floppies take turns
reg [1:0] owner = 2'd0;               // 1 QL-SD, 2 floppies
reg       ack_seen = 1'b0;
always @(posedge clk)
	case (owner)
	2'd0: begin
		ack_seen <= 1'b0;
		if (!sd_ack) begin
			if (card_rd || card_wr) owner <= 2'd1;
			else if (|fdc_rd || |fdc_wr) owner <= 2'd2;
		end
	end
	default: begin
		if (sd_ack) ack_seen <= 1'b1;
		else if (ack_seen) owner <= 2'd0;
	end
	endcase

assign card_ack    = sd_ack && (owner == 2'd1);
assign fdc_ack     = sd_ack && (owner == 2'd2);
assign sd_lba      = (owner == 2'd2) ? fdc_lba : card_lba;
assign sd_rd       = (owner == 2'd1) ? {3'd0, card_rd} : (owner == 2'd2) ? {fdc_rd, 1'b0} : 4'd0;
assign sd_wr       = (owner == 2'd1) ? {3'd0, card_wr} : (owner == 2'd2) ? {fdc_wr, 1'b0} : 4'd0;
assign sd_buff_din = (owner == 2'd2) ? fdc_din : card_din;

reg [21:0] led_cnt = 22'd0;
always @(posedge clk)
	if (sd_ack || ioctl_download) led_cnt <= 22'h3fffff;
	else if (led_cnt != 22'd0) led_cnt <= led_cnt - 22'd1;
assign led = mdv_led || fdc_led || (led_cnt != 22'd0);

assign qs_active = qs_en;
qsound qsound
(
	.clk       ( clk         ),
	.reset     ( reset       ),
	.opt_2mhz  ( opt_qs_2mhz ),
	.wr_stb    ( wr_stb      ),
	.sel       ( a_qsio      ),
	.a12       ( a[12]       ),
	.a1        ( a[1]        ),
	.ds        ( act_ds      ),
	.din       ( cpu_dout    ),
	.dout      ( qs_q        ),
	.ch_a      ( ay_a        ),
	.ch_b      ( ay_b        ),
	.ch_c      ( ay_c        )
);

endmodule
