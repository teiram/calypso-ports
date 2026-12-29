// sam_core.sv
//
// The SAM Coupe: CPU, ASIC, memory, sound and drives. From SamCoupe.sv of
// gyurco/SAMCoupe_MIST, by Sorgelig, with:
//   - rtl/sam_fdc.sv, a WD1772, for each drive (it was a WD1793)
//   - the SID of rampa069/verilog-mos-sid
//   - left and right as they are: they were swapped
//   - tapes (TAP and TZX)
//   - an Atom Lite in the place of the drive 2
//   - MIDI, the clock of the SAMBUS, more DACs, the VoiceBox, 256K and the size of the external RAM
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.
//
// Calypso: the tapes are at 500000, after the 4 MB of the external RAM, for the 8 MB SDRAM
//
//============================================================================
//  SAM Coupe replica
//  Copyright (C) 2016-2020 Sorgelig
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//============================================================================

module sam_core
(
	input         clk_sys,         // 48 MHz
	input         clk_mem,         // 96 MHz
	input         clk_cap,         // clk_mem + 7.5 ns
	input         locked,
	input         reset_in,

	input   [2:0] opt_speed,
	input   [1:0] opt_zxspeed,
	input   [1:0] opt_ext,         // external RAM: 1 MB, 2 MB, 4 MB, none
	input         opt_256k,
	input         opt_tape_man,    // the tape does not start alone
	input         tape_play,       // one clock: play or stop
	input         tape_rew,        // one clock: to its start
	input         opt_atom,        // Atom Lite in the place of the drive 2
	input   [1:0] opt_dac,         // 7C-7F: Blue Alpha (sampler and VoiceBox), SAMVox, Paula, none
	input         opt_wprot,
	input         opt_fastdisk,
	input         opt_sid8580,
	input         opt_imgd,        // the image that is mounted is an IMG of the +D

	inout  [15:0] SDRAM_DQ,
	output [12:0] SDRAM_A,
	output        SDRAM_DQML,
	output        SDRAM_DQMH,
	output  [1:0] SDRAM_BA,
	output        SDRAM_nCS,
	output        SDRAM_nWE,
	output        SDRAM_nRAS,
	output        SDRAM_nCAS,
	output        SDRAM_CKE,

	input         ioctl_download,
	input         ioctl_wr,
	input  [24:0] ioctl_addr,
	input   [7:0] ioctl_dout,
	input   [5:0] ioctl_index,

	input   [2:0] img_mounted,     // drive 1, drive 2, card of the Atom Lite
	input  [40:0] img_size,
	output [31:0] sd_lba,
	output  [2:0] sd_rd,
	output  [2:0] sd_wr,
	input         sd_ack,
	input   [8:0] sd_buff_addr,
	input   [7:0] sd_buff_dout,
	output  [7:0] sd_buff_din,
	input         sd_buff_wr,

	input         key_strobe,
	input         key_pressed,
	input         key_extended,
	input   [7:0] key_code,
	input  [24:0] ps2_mouse,
	input   [7:0] joystick_0,
	input   [7:0] joystick_1,

	output  [1:0] R,
	output  [1:0] G,
	output  [1:0] B,
	output        I,
	output        HBlank,
	output        VBlank,
	output        HSync,
	output        VSync,

	input  [63:0] rtc,             // the clock of the board
	output        midi_out,
	input         midi_in,

	output signed [15:0] audio_l,
	output signed [15:0] audio_r,
	output        led
);

wire  [7:0] float_bus;
reg  ce_1m;
reg  ce_psg;   //8MHz
reg  ce_6mp;
reg  ce_6mn;
reg  ce_24m;
reg  cpu_en;
reg  cpu_p;
reg  cpu_n;

wire ce_cpu_p = cpu_en & cpu_p;
wire ce_cpu_n = cpu_en & cpu_n;

reg [2:0] req_speed, cpu_speed = 0;
always_comb begin
	casex({turbo_boot, !video_mode && (opt_zxspeed == 2)})
		'b1X: req_speed = 5;
		'b01: req_speed = 0;
		'b00: req_speed = 3'd1 + opt_speed;
	default: req_speed = 1;
	endcase
end

reg turbo_boot = 0;
always @(posedge clk_sys) begin
	reg old_rd, skip;
	old_rd <= port_rd;

	if(reset) {skip,turbo_boot} <= 1;
	else if(~old_rd & port_rd & kbdr_sel) begin
		skip <= 1;
		if(skip) turbo_boot <= 0;
	end
end

localparam logic [4:0] cpu_max[6] = '{13, 7, 7, 4, 3, 1};
localparam logic [4:0] cpu_mid[6] = '{6,  4, 4, 2, 2, 0};

reg [2:0] ce_cnt = 0;
reg [2:0] psg_div = 0;
reg [4:0] cpu_div = 0;
reg [5:0] meg_div = 0;
reg       cnt_en  = 1;
reg       spd_skip;
always @(posedge clk_sys) begin
	ce_cnt <=  ce_cnt + 1'd1;
	ce_24m  <= !ce_cnt[1];
	ce_6mp  <= !ce_cnt[2] & !ce_cnt[1:0];
	ce_6mn  <=  ce_cnt[2] & !ce_cnt[1:0];

	{cpu_p, cpu_n} <= 0;
	if(cnt_en & ~(ram_busy & (cpu_speed >= 3) & (cpu_div == (cpu_mid[cpu_speed])))) begin
		cpu_div <= cpu_div + 1'd1;
		if(cpu_div >= cpu_max[cpu_speed]) cpu_div <= 0;

		if(!cpu_div) cpu_en <= ~((cpu_speed == 1) & (ram_wait | io_wait));

		cpu_p <= (cpu_div == 0);
		cpu_n <= (cpu_div == cpu_mid[cpu_speed]);
	end

	if((cpu_speed != req_speed) & nWR & nRD & ce_cpu_p) begin
		cpu_div <= 1;
		cnt_en  <= 0;
		spd_skip    <= 0;
	end

	if(~cnt_en & !ce_cnt) begin
		spd_skip <= 1;
		if(spd_skip) begin
			cpu_speed <= req_speed;
			cnt_en    <= 1;
		end
	end

	psg_div <= psg_div + 1'd1;
	if(psg_div == 5) psg_div <= 0;
	ce_psg  <= !psg_div;

	meg_div <= meg_div + 1'd1;
	if(meg_div == 47) meg_div <= 0;
	ce_1m  <= !meg_div;
end

// Contention model
wire ram_acc = ~nMREQ & nRFSH & ~rom0_sel & ~rom1_sel & ~ext_ram;
wire io_acc  = ~nIORQ & ~(nRD & nWR) & nM1 & &addr[7:3];
reg  ram_wait, io_wait;

always @(posedge clk_sys) begin
	reg old_ram, old_io, old_memcont, old_iocont;

	old_ram <= ram_acc;
	if(~old_ram & ram_acc & mem_contention) ram_wait <= 1;

	old_memcont <= mem_contention;
	if(~mem_contention & old_memcont) ram_wait <= 0;

	old_io  <= io_acc;
	if(~old_io & io_acc & io_contention) io_wait <= 1;

	old_iocont  <= io_contention;
	if(~io_contention & old_iocont) io_wait <= 0;
end


///////////////////   CPU   ///////////////////
wire [15:0] addr;
reg   [7:0] cpu_din;
wire  [7:0] cpu_dout;
wire        nM1;
wire        nMREQ;
wire        nIORQ;
wire        nRD;
wire        nWR;
wire        nRFSH;
reg         nINT;
reg         reset;
wire        cold_reset = (mod[1] & Fn[11]) | init_reset;
wire        warm_reset =  mod[2] & Fn[11];
wire        port_we    = ~nIORQ & ~nWR & nM1;
wire        port_rd    = ~nIORQ & ~nRD & nM1;

always @(posedge clk_sys) reset <= reset_in | cold_reset | warm_reset | (ioctl_download && ioctl_index == 1);
always @(posedge clk_sys) if(ce_cpu_p) nINT <= ~(INT_line | INT_frame | INT_midi | INT_midi_in);

T80pa cpu
(
	.RESET_n(~reset),
	.CLK(clk_sys),
	.CEN_p(ce_cpu_p),
	.CEN_n(ce_cpu_n),
	.WAIT_n(1),
	.INT_n(nINT),
	.NMI_n((mod[2:1]==0) & Fn[11]),
	.BUSRQ_n(1),
	.M1_n(nM1),
	.MREQ_n(nMREQ),
	.IORQ_n(nIORQ),
	.RD_n(nRD),
	.WR_n(nWR),
	.RFSH_n(nRFSH),
	.HALT_n(),
	.A(addr),
	.DO(cpu_dout),
	.DI(cpu_din)
);

always_comb begin
	case({nMREQ, ~nM1 | nIORQ | nRD})
	    'b01: cpu_din = ~ram_miss ? ram_dout : 8'hFF;
	    'b10: cpu_din = asic_dout;
	 default: cpu_din = 8'hFF;
	endcase
end

reg init_reset = 1;
always @(posedge clk_sys) begin
	reg old_download;
	old_download <= ioctl_download;
	if(~ioctl_download & old_download & !ioctl_index) init_reset <= 0;
end


//////////////////   MEMORY   //////////////////
reg  [24:0] ram_addr;
always_comb begin
	casex({rom0_sel | rom1_sel, ext_ram, addr[15:14]})
		'b1X_XX: ram_addr = {4'h8, atom_rom, addr[15], addr[13:0]};
		'b01_X0: ram_addr = {ext_c_off,      addr[13:0]};
		'b01_X1: ram_addr = {ext_d_off,      addr[13:0]};
		'b00_00: ram_addr = {page_ab,        addr[13:0]};
		'b00_01: ram_addr = {page_ab + 1'b1, addr[13:0]};
		'b00_10: ram_addr = {page_cd,        addr[13:0]};
		'b00_11: ram_addr = {page_cd + 1'b1, addr[13:0]};
	endcase
end

// The memory that is not there gives FF: with 256K, the pages 16-31
reg        int_256k, ram_miss;
reg  [1:0] ext_size;
wire [7:0] ext_page = addr[14] ? ext_d : ext_c;
wire       ext_miss = (ext_size == 3) | (ext_page[7] & (ext_size != 2)) | (ext_page[6] & (ext_size == 0));
always @(posedge clk_sys) begin
	if(reset) begin
		int_256k <= opt_256k;
		ext_size <= opt_ext;
	end
	ram_miss <= ~(rom0_sel | rom1_sel) & (ext_ram ? ext_miss : (int_256k & ram_addr[18]));
end

wire       ram_busy;
wire [7:0] ram_dout;
wire       tape_over = (ioctl_index == 2) & (ioctl_addr >= 25'h380000);
sdram ram
(
	.*,
	.clk_cap(clk_cap),
	.init(~locked),
	.clk(clk_mem),
	.addr(ram_addr),
	.dout(ram_dout),
	.din(cpu_dout),
	.we(~(rom0_sel | rom1_sel | ram_wp) & ~nMREQ & ~nWR & ~ram_miss),
	.rd(~nMREQ & ~nRD),

	.vid_addr1(vram_addr1),
	.vid_addr2(vram_addr2),
	.vid_data1(vram_dout1),
	.vid_data2(vram_dout2),

	.misc_addr(tape_go ? {1'b0, tape_mem} + 25'h500000 : (ioctl_index == 2) ? ioctl_addr + 25'h480000 : (ioctl_index == 1) ? {ioctl_addr[24:16], 1'b1, ioctl_addr[14:0]} : ioctl_addr),
	.misc_din(ioctl_dout),
	.misc_dout(tape_byte),
	.misc_rd(tape_mem_rd),
	.misc_we(ioctl_wr & ~tape_over),
	.misc_busy(tape_mem_busy)
);

// A tape, in the SDRAM from 500000 (ioctl_addr begins at 80000). There is space for 3 MB,
// what is after that is not loaded
wire        tape_go = ~ioctl_download;
wire [23:0] tape_mem;
wire        tape_mem_rd, tape_mem_busy;
wire  [7:0] tape_byte;
wire        tape_on, tape_ear;
reg  [23:0] tape_size;
reg  [15:0] m1_addr;
reg         fe_rd, tape_frame;
always @(posedge clk_sys) begin
	reg old_rd, old_int;
	if(ioctl_wr && ioctl_index == 2 && ~tape_over) tape_size <= 24'(ioctl_addr - 25'h07FFFF);
	if(~nM1 & ~nMREQ & ~nRD) m1_addr <= addr;
	old_rd     <= port_rd & kbdr_sel;
	fe_rd      <= port_rd & kbdr_sel & ~old_rd;
	old_int    <= INT_frame;
	tape_frame <= INT_frame & ~old_int;
end
sam_tape tape
(
	.clk(clk_sys), .reset(reset),
	.load(ioctl_download && ioctl_index == 2), .size(tape_size),
	.play_key(tape_play), .rew_key(tape_rew), .auto_on(~opt_tape_man),
	.mem_addr(tape_mem), .mem_rd(tape_mem_rd), .mem_busy(tape_mem_busy), .mem_data(tape_byte),
	.frame(tape_frame), .fe_rd(fe_rd), .fe_from({addr[15:8], m1_addr}),
	.playing(tape_on), .ear(tape_ear)
);


// The Atom Lite, and its ROM if there is one (SAMCOUPE.R01), that starts B-DOS from the card
reg        atom_on = 0, have_r01 = 0, atom_rom = 0;
always @(posedge clk_sys) begin
	if(ioctl_download && ioctl_index == 1) have_r01 <= 1; // before its reset ends
	if(reset) begin
		atom_on  <= opt_atom;
		atom_rom <= opt_atom & have_r01;
	end
end

//////////////////////  EXT.RAM  ////////////////////
reg  [7:0] ext_c;
reg  [7:0] ext_d;
wire [8:0] ext_c_off = 9'h40 + ext_c;
wire [8:0] ext_d_off = 9'h40 + ext_d;

wire       ext_c_sel = (addr[7:0] == 128);
wire       ext_d_sel = (addr[7:0] == 129);

always @(posedge clk_sys) begin
	reg old_we;
	old_we <= port_we;
	if(port_we & ~old_we) begin
		if(ext_c_sel) ext_c <= cpu_dout;
		if(ext_d_sel) ext_d <= cpu_dout;
	end
end


////////////////////  ASIC PORTS  ///////////////////
reg  [7:0] brdr;
wire [3:0] border_color = {brdr[5], brdr[2:0]};
wire       ear_out  = brdr[4];
wire       mic_out  = 0; // brdr[3]; it seems not used in SAM Coupe.

reg  [7:0] lmpr;
wire [4:0] page_ab  = lmpr[4:0];
wire       rom0_sel =~lmpr[5] & !addr[15:14];
wire       rom1_sel = lmpr[6] & &addr[15:14];
wire       ram_wp   = lmpr[7] & !addr[15:14];

reg  [7:0] hmpr;
wire [4:0] page_cd  = hmpr[4:0];
wire [1:0] mode3_hi = hmpr[6:5];
wire       ext_ram  = hmpr[7] &  addr[15];

wire       sid_sel  = (addr[7:0] == 212); // D4
wire       fdd_sel  = &addr[7:5] & ~addr[3]; // 224-231(E0-E7), 240-247(F0-F7)
wire       lpt_sel  = (addr[7:2] == 6'b111010); // E8-EB
//clut, hpen, lpen  = (addr[7:0] == 248); // F8
wire       stat_sel = (addr[7:0] == 249); // F9
wire       lmpr_sel = (addr[7:0] == 250); // FA
wire       hmpr_sel = (addr[7:0] == 251); // FB
//         vmpr_sel = (addr[7:0] == 252); // FC
wire       midi_sel = (addr[7:0] == 253); // FD
wire       kbdr_sel = (addr[7:0] == 254); // FE
wire       brdr_sel = (addr[7:0] == 254); // FE
//         attr_sel = (addr[7:0] == 255); // FF

always @(posedge clk_sys) begin
	reg old_we;
	
	if(reset) begin
		lmpr <= 0;
		hmpr <= 0;
		brdr <= 0;
	end else begin
		old_we <= port_we;
		if(port_we & ~old_we) begin
			if(brdr_sel) brdr <= cpu_dout;
			if(lmpr_sel) lmpr <= cpu_dout;
			if(hmpr_sel) hmpr <= cpu_dout;
		end
	end
end

reg [7:0] asic_dout;
always_comb begin
	casex({kbdr_sel, stat_sel, lmpr_sel, hmpr_sel, vid_sel, fdd_sel, kjoy_sel, lpt_sel, rtc_sel, ba_sel, vbox_sel, midi_sel})
		'b1XXXXXXXXXXX: asic_dout = {soff, ~tape_in, 1'b0, hid_data};
		'b01XXXXXXXXXX: asic_dout = {key_data[7:5], ~INT_midi, ~INT_frame, ~INT_midi_in, 1'b1, ~INT_line};
		'b001XXXXXXXXX: asic_dout = lmpr;
		'b0001XXXXXXXX: asic_dout = hmpr;
		'b00001XXXXXXX: asic_dout = vid_dout;
		'b000001XXXXXX: asic_dout = fdd1_io ? fdd1_dout : atom_on ? atom_dout : fdd2_dout;
		'b0000001XXXXX: asic_dout = {2'b00, joystick_0[5:0] | joystick_1[5:0]};
		'b00000001XXXX: asic_dout = 0; // fake LPT port.
		'b000000001XXX: asic_dout = {4'h0, rtc_dout};
		'b0000000001XX: asic_dout = ba_dout;
		'b00000000001X: asic_dout = {7'b0001100, vbox_busy};
		'b000000000001: asic_dout = midi_data;
		'b000000000000: asic_dout = float_bus;
	endcase
end

// One clock for each write to a port
reg  port_we_d;
always @(posedge clk_sys) port_we_d <= port_we;
wire port_wr = port_we & ~port_we_d;

wire       INT_midi;
wire       midi_tx;            // TXFMST: a byte is going out
wire       INT_midi_in, midi_rx;
wire [7:0] midi_data;
sam_midi midi
(
	.clk(clk_sys), .ce_1m(ce_1m), .reset(reset),
	.wr(port_wr & midi_sel), .din(cpu_dout),
	.busy(midi_tx), .irq(INT_midi), .tx_pin(midi_out),
	.rx_pin(midi_in), .thru(brdr[6]), .rx(midi_rx), .rx_data(midi_data), .rx_irq(INT_midi_in)
);

wire       rtc_sel = (addr[7:0] == 239) & ~&addr[15:9]; // EF, but not FEEF and FFEF
wire [3:0] rtc_dout;
wire [47:0] clk_now;
wire  [3:0] clk_week;
wire       atom_ck_wr, atom_ck_hold;
wire [2:0] atom_ck_a;
wire [7:0] atom_ck_din;
sam_clock clock
(
	.clk(clk_sys), .ce_1m(ce_1m), .reset(reset),
	.wr(port_wr & rtc_sel), .a(addr[15:12]), .din(cpu_dout[3:0]), .dout(rtc_dout),
	.wr2(atom_ck_wr), .a2(atom_ck_a), .din2(atom_ck_din), .hold2(atom_ck_hold & atom_on), .now(clk_now), .now_week(clk_week),
	.rtc(rtc)
);

////////////////////   AUDIO   ///////////////////
wire [7:0] psg_ch_l;
wire [7:0] psg_ch_r;
wire       tape_in = tape_on & ~tape_ear; // 1 without a tape
wire       tape_snd = tape_on & tape_ear;

saa1099 psg
(
	.clk_sys(clk_sys),
	.ce(ce_psg),
	.rst_n(~reset),
	.cs_n((addr[7:0] != 255) | nIORQ),
	.a0(addr[8]),
	.wr_n(nWR),
	.din(cpu_dout),
	.out_l(psg_ch_l),
	.out_r(psg_ch_r)
);

wire       ba_sel;
wire [7:0] ba_dout, dac_l1, dac_r1, dac_l2, dac_r2;
sam_dac dac
(
	.clk(clk_sys), .ce_1m(ce_1m), .reset(reset), .opt_7c(opt_dac),
	.wr(port_wr), .addr(addr), .din(cpu_dout),
	.ba_sel(ba_sel), .ba_dout(ba_dout),
	.l1(dac_l1), .r1(dac_r1), .l2(dac_l2), .r2(dac_r2)
);

// The VoiceBox of Blue Alpha: FF7F
wire        vbox_sel = (addr == 16'hFF7F) & (opt_dac == 0);
wire        vbox_busy;
wire signed [13:0] vbox_out;
sam_voice voice
(
	.clk(clk_sys), .ce_1m(ce_1m), .reset(reset),
	.wr(port_wr & vbox_sel), .din(cpu_dout[5:0]), .busy(vbox_busy),
	.sample(), .stb(), .out(vbox_out)
);

// SID, at 1 MHz. The register is taken once, with the data that the CPU keeps in the bus
wire signed [17:0] sid_out;
reg        sid_cs;
always @(posedge clk_sys) begin
	reg old_we;
	old_we <= port_we;
	sid_cs <= port_we & ~old_we & sid_sel & |video_mode; // not in the ZX mode
end

sid_top #(.MULTI_FILTERS(0), .DUAL(0)) sid
(
	.reset(reset),
	.clk(clk_sys),
	.ce_1m(ce_1m),
	.cs(sid_cs),
	.we(1'b1),
	.addr(addr[12:8]),
	.data_in(cpu_dout),
	.data_out(),
	.fc_offset_l(13'd0), .pot_x_l(8'd0), .pot_y_l(8'd0), .ext_in_l(18'd0), .audio_l(sid_out),
	.fc_offset_r(13'd0), .pot_x_r(8'd0), .pot_y_r(8'd0), .ext_in_r(18'd0), .audio_r(),
	.filter_en(1'b1),
	.mode(opt_sid8580),
	.cfg(2'd0),
	.ld_clk(clk_sys), .ld_addr(12'd0), .ld_data(16'd0), .ld_wr(1'b0)
);

// The mixer. The outputs of the SAA1099, the DAC, the speaker and the 6581 have a constant
// level of their own: sam_dcblock takes it away
reg signed [21:0] mix_l, mix_r;
reg         [8:0] dac_l, dac_r;
always @(posedge clk_sys) begin
	dac_l <= dac_l1 + dac_l2;
	dac_r <= dac_r1 + dac_r2;
	mix_l <= $signed({4'b0000, psg_ch_l, psg_ch_l, 2'd0}) + $signed({3'b000, dac_l, dac_l[8:1], 2'd0}) + $signed({4'b0000, ear_out, 1'b0, tape_snd, 15'd0}) + $signed({{3{sid_out[17]}}, sid_out, 1'b0}) + $signed({{3{vbox_out[13]}}, vbox_out, 5'd0});
	mix_r <= $signed({4'b0000, psg_ch_r, psg_ch_r, 2'd0}) + $signed({3'b000, dac_r, dac_r[8:1], 2'd0}) + $signed({4'b0000, ear_out, 1'b0, tape_snd, 15'd0}) + $signed({{3{sid_out[17]}}, sid_out, 1'b0}) + $signed({{3{vbox_out[13]}}, vbox_out, 5'd0});
end
sam_dcblock dcl(.clk(clk_sys), .ce(ce_1m), .in(mix_l), .out(audio_l));
sam_dcblock dcr(.clk(clk_sys), .ce(ce_1m), .in(mix_r), .out(audio_r));


////////////////////   VIDEO   ///////////////////
wire [18:0] vram_addr1;
wire [18:0] vram_addr2;
wire        vram_rd1;
wire        vram_rd2;
wire [15:0] vram_dout1;
wire [15:0] vram_dout2;
wire  [7:0] vid_dout;
wire        vid_sel;
wire        soff = (brdr[7] & video_mode[1]) | turbo_boot;
wire        INT_line;
wire        INT_frame;
wire        mem_contention;
wire        io_contention;
wire  [1:0] video_mode;

video video
(
	.*,
	.wide(0),
	.full_zx(opt_zxspeed == 1),
	.int_256k(int_256k),
	.din(cpu_dout),
	.dout(vid_dout),
	.dout_en(vid_sel),
	.float_bus(float_bus)
);

////////////////////   HID   /////////////////////
wire [11:1] Fn;
wire  [2:0] mod;
wire  [7:0] key_data;
reg         autostart;
keyboard kbd( .*, .restart(rom0_sel & (addr == 0) & ~nMREQ & ~nRD));

wire        kjoy_sel = (addr[7:0] == 'h1F);
wire  [4:0] hid_data = key_data[4:0] & mouse_data
	& (addr[12] ? 5'b11111 : ~{joystick_0[1],  joystick_0[0], joystick_0[2], joystick_0[3], joystick_0[4] | joystick_0[5]})
	& (addr[11] ? 5'b11111 : ~{joystick_1[4] | joystick_1[5], joystick_1[3], joystick_1[2], joystick_1[0],  joystick_1[1]});

wire  [4:0] mouse_data;
mouse mouse( .*, .dout(mouse_data), .rd(kbdr_sel & &addr[15:8] & nM1 & ~nIORQ & ~nRD));


///////////////////   FDC   ///////////////////
// One for each drive: E0-E7 and F0-F7, A2 is the side
wire        fdc_io    = fdd_sel & ~nIORQ & nM1;
wire        fdd1_io   = fdc_io & ~addr[4];
wire        fdd2_io   = fdc_io &  addr[4] & ~atom_on;
wire        atom_io   = fdc_io &  addr[4] &  atom_on;
wire  [7:0] atom_dout, atom_buf_dout;
wire [31:0] atom_lba;
wire        atom_led;
wire  [7:0] fdd1_dout, fdd2_dout;
wire  [7:0] fdd1_buf_dout, fdd2_buf_dout;
wire [31:0] fdd1_lba, fdd2_lba;
wire        fdd1_loading, fdd1_present;
wire  [1:0] fdd_led;
wire  [2:0] fdd_rd, fdd_wr;

// The SD card is for one of them at a time
reg   [1:0] sd_own = 0;
reg         sd_busy = 0, sd_acked = 0;
wire  [2:0] sd_sel = 3'd1 << sd_own;
wire  [1:0] sd_next = (sd_own == 2) ? 2'd0 : sd_own + 1'd1;
always @(posedge clk_sys) begin
	if(~sd_busy) begin
		sd_acked <= 0;
		if(|((fdd_rd | fdd_wr) & sd_sel)) sd_busy <= 1;
		else if(~sd_ack) sd_own <= sd_next;
	end else begin
		if(sd_ack) sd_acked <= 1;
		if(~sd_ack & (sd_acked | ~|((fdd_rd | fdd_wr) & sd_sel))) begin // it ended, or it is no longer asked
			sd_busy <= 0;
			sd_own  <= sd_next;
		end
	end
end
assign sd_rd       = {3{sd_busy}} & fdd_rd & sd_sel;
assign sd_wr       = {3{sd_busy}} & fdd_wr & sd_sel;
assign sd_buff_din = sd_own[1] ? atom_buf_dout : sd_own[0] ? fdd2_buf_dout : fdd1_buf_dout;
assign sd_lba      = sd_own[1] ? atom_lba      : sd_own[0] ? fdd2_lba      : fdd1_lba;
wire  [2:0] fdd_ack = {3{sd_ack & sd_busy}} & sd_sel;
assign led         = |fdd_led | atom_led | ioctl_download;

sam_fdc fdd1
(
	.clk(clk_sys), .reset(reset),
	.rd(fdd1_io & ~nRD), .wr(fdd1_io & ~nWR), .addr(addr[1:0]), .side_in(addr[2]), .din(cpu_dout), .dout(fdd1_dout),
	.fast(opt_fastdisk), .wprot(opt_wprot),
	.img_mounted(img_mounted[0]), .img_size(img_size[31:0]), .layout(opt_imgd), .present(fdd1_present), .loading(fdd1_loading),
	.sd_lba(fdd1_lba), .sd_rd(fdd_rd[0]), .sd_wr(fdd_wr[0]), .sd_ack(fdd_ack[0]),
	.sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(fdd1_buf_dout), .sd_buff_wr(sd_buff_wr),
	.led(fdd_led[0])
);

sam_fdc fdd2
(
	.clk(clk_sys), .reset(reset),
	.rd(fdd2_io & ~nRD), .wr(fdd2_io & ~nWR), .addr(addr[1:0]), .side_in(addr[2]), .din(cpu_dout), .dout(fdd2_dout),
	.fast(opt_fastdisk), .wprot(opt_wprot),
	.img_mounted(img_mounted[1]), .img_size(img_size[31:0]), .layout(opt_imgd), .present(), .loading(),
	.sd_lba(fdd2_lba), .sd_rd(fdd_rd[1]), .sd_wr(fdd_wr[1]), .sd_ack(fdd_ack[1]),
	.sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(fdd2_buf_dout), .sd_buff_wr(sd_buff_wr),
	.led(fdd_led[1])
);

sam_atom atom
(
	.clk(clk_sys), .reset(reset),
	.rd(atom_io & ~nRD), .wr(atom_io & ~nWR), .addr(addr[2:0]), .din(cpu_dout), .dout(atom_dout), .wprot(opt_wprot),
	.img_mounted(img_mounted[2]), .img_size(img_size),
	.sd_lba(atom_lba), .sd_rd(fdd_rd[2]), .sd_wr(fdd_wr[2]), .sd_ack(fdd_ack[2]),
	.sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(atom_buf_dout), .sd_buff_wr(sd_buff_wr),
	.led(atom_led),
	.clk_time(clk_now), .clk_week(clk_week), .clk_wr(atom_ck_wr), .clk_a(atom_ck_a), .clk_din(atom_ck_din), .clk_hold(atom_ck_hold)
);

always @(posedge clk_sys) begin
	reg old_busy;
	reg [19:0] counter;

	if(reset) begin
		autostart <= 0;
		counter   <= 0;
	end else begin
		old_busy <= fdd1_loading;
		if(old_busy & ~fdd1_loading & fdd1_present) begin
			autostart <= 1;
			counter   <= 20'd1000000;
		end else if(ce_6mp && counter != 0) begin
			counter   <= counter - 1'd1;
			if(counter == 1) autostart <= 0;
		end
	end
end

endmodule

// Takes away the constant level (2.4 Hz high-pass) and gives 16 bits
module sam_dcblock
(
	input                    clk,
	input                    ce,
	input      signed [21:0] in,
	output reg signed [15:0] out
);
reg  signed [37:0] acc = 0;
wire signed [22:0] d = in - $signed(acc[37:16]);
wire signed [19:0] s = d[22:3];
always @(posedge clk) if(ce) begin
	acc <= acc + d;
	out <= (s > 20'sd32767) ? 16'sd32767 : (s < -20'sd32768) ? -16'sd32768 : s[15:0];
end
endmodule
