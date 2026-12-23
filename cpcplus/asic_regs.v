//============================================================================
//  Amstrad Plus ASIC register page (&4000-&7FFF when enabled).
//
// Holds the ASIC page that plus_mmu decodes (RMR2 D4:D3=11 after unlock):
// sprite pixel RAM, sprite position and magnification registers, the 32x12-bit
// palette with its legacy PENR/INKR translation, the raster, interrupt and DMA
// registers, and the read-back rules (masks, mirrors, open bus).
//
// Sources:
// - [ARNOLD] Arnold V specification (App.1 is the register map)
// - [ARNOLD-REV] revised Arnold V specification
// - [KT] Kevin Thacker, "Extra CPC Plus Hardware Information"
// - [QUASAR] Quasar, "L'ASIC"
//
// asic_cs selects the enabled &4000-&7FFF window by address alone.
// mem_rd and mem_wr qualify CPU reads and writes separately.
// D_out is FF when no register answers. read_driven separates that case
// from a register that really reads FF.
// HARDWARE VERIFIED [ASIC-OPEN-BUS]: unclaimed page reads return the last
// memory byte on the bus; the motherboard supplies it.
//
// Writes land only in the registers and RAM here. The caller must also
// suppress the main-memory cycle while the page is enabled.
//
// Modelling choices:
// - A write to sprite offset +3 stores Y high only. [ARNOLD-REV] and [KT]
//   conflict on whether +3 also mirrors magnification; +4..+7 do.
// - Sprite RAM, palette and position registers power up as zero. The documents
//   leave most of them undefined, including the border. The reset import below
//   then sets the pens to colour 0 (grey 666) and the border to colour 16
//   (blue 006) on a cold Gate Array reset. An ASIC-only reset imports the
//   retained Gate Array colours.
//
// This module implements no CRTC behaviour, so no Compendium attribution
// applies. The legacy colour table has the same [KT] values as asic_video.
//============================================================================

module asic_regs
(
	input        clk,
	input        reset,

	// CPU-side memory bus into the enabled page
	input        asic_cs,      // Plus ASIC window select, independent of mem_rd and mem_wr
	input        mem_wr,
	input        mem_rd,
	input [13:0] A,            // page offset (&0000 = &4000)
	input  [7:0] D_in,

	// Wired-AND-neutral read data: 1s wherever this module does not answer
	output [7:0] D_out,
	output       read_driven, // readable register selected, including FF data

	// Accepted legacy palette write from asic_ga_timing ([ARNOLD §2.2]
	// secondary port). Each accepted INKR write maps its 5-bit hardware colour
	// into the palette entry at the pointer. It is an event rather than a
	// change in the stored value, so repeating the same write restores the
	// entry. ADDR is 0..15 for pens and 16 for the border. The producer gates
	// WR with reset. A snapshot restore must not drive WR, or it would
	// overwrite the restored 12-bit palette. This is the only runtime path
	// from the legacy port to the palette.
	input        leg_pal_wr,
	input  [4:0] leg_pal_addr,
	input  [4:0] leg_pal_data,

	// Legacy Gate Array registers, used only for the reset import. They are
	// sampled once, on the first clock after reset (see import_pending), so an
	// idle value can never overwrite a later page write.
	input  [4:0]  leg_border,
	input [79:0]  leg_inkr,     // entry k at [k*5 +: 5]

	// Video-side palette read port. It runs freely and the CPU does not
	// disturb it.
	input  [4:0]  pal_raddr,
	output [11:0] pal_rdata,   // palette word {G,R,B} nibbles

	// Register bytes used by the other ASIC modules
	output [7:0] pri, splt, sscr, ivr, ssa_hi, ssa_lo, dcsr,

	// DCSR bit 7, "last acknowledge was raster". asic_ga_timing owns the
	// level, snapshot restore included; this module only reflects it.
	input        intack_raster,

	// Interrupt vector. On every acknowledge the ASIC drives (IVR & &F8) |
	// source, with raster at the highest priority ([ARNOLD §2.7]). For an
	// acknowledge with no request pending, see ASIC-VECTOR-EMPTY below.
	input        intack,        // M1 & ASIC-side IORQ pulse
	input        intack_m1,     // M1 window, includes gap between shaped pulses
	input        int_pending,   // raster interrupt asserted (INT_N low)
	output [7:0] vec_byte,
	output       vec_valid,     // high while the vector occupies the bus

	// DMA interrupt requests, asserted by asic_dma on an INT instruction. They
	// set the DCSR flags.
	input  [2:0] dma_int_set,  // {ch2, ch1, ch0}
	input        dma_exec,     // DCSR bit 3 (asic_dma execute cycle)

	// ---- Sprite services for asic_sprites ----
	// Registered second read of the sprite RAM. A CPU page read has priority.
	// ADDR = {sprite[3:0], row[3:0], byte[2:0]}. DATA returns the two
	// consecutive nibbles of that byte position as {odd, even}. ACK pulses one
	// clock after each granted edge.
	input               sprq_req,
	input        [10:0] sprq_addr,
	output       [7:0]  sprq_data,
	output reg          sprq_ack,

	// Pixel-data access: high while the CPU reads or writes any byte of a
	// sprite's 256-byte image. IDX is the sprite. Sprite register accesses
	// (&6000) do not assert it and do not blank the sprite ([ARNOLD §2.1]).
	output              spr_acc_en,
	output       [3:0]  spr_acc_idx,
	output              spr_wr_en,
	output       [11:0] spr_wr_addr,
	output       [3:0]  spr_wr_data,
	input        [3:0]  spr_rd_data,   // the pixels are in sprites_tdm
	output              spr_attr_wr,   // write of a position or magnification

	// Live attribute view for the sprite engine
	input          snap_spr_rd,
	input  [10:0]  snap_spr_addr,
	output reg [7:0] snap_spr_rdata,
	output [383:0] snap_pal,
	output   [6:0] snap_dcsr,    // DCSR without bit 3 (dma_exec)

	output [159:0] spr_x_view,   // sprite n X[9:0] at [n*10 +: 10]
	output [143:0] spr_y_view,   // sprite n Y[8:0] at [n*9 +: 9]
	output  [63:0] spr_mag_view, // sprite n magnification at [n*4 +: 4]

	// Sprite colour entries 17..31 (colour c at [(c-1)*12 +: 12])
	output [179:0] spr_pal_view,

	// ---- DMA sound channels ----
	output [7:0] sar0_lo, output [7:0] sar0_hi, output [7:0] ppr0, output sar0_wr,
	output [7:0] sar1_lo, output [7:0] sar1_hi, output [7:0] ppr1, output sar1_wr,
	output [7:0] sar2_lo, output [7:0] sar2_hi, output [7:0] ppr2, output sar2_wr,
	// One pulse per CPU write to a PPR, raised when the write strobe is
	// released. The new PPR byte is visible in the same clock. Snapshot writes
	// never raise it. asic_dma acts on the pulse while a pause is counting; at
	// other times the write only updates the byte.
	output       ppr0_wr, output ppr1_wr, output ppr2_wr,
	output [2:0] dcsr_ena_out,
	input  [2:0] dcsr_ena_clr,
	output       dma_int_req,

	// ---- SNA v3 snapshot loading ----
	input        sna_wr,
	input [13:0] sna_addr,
	input  [7:0] sna_data,

	// ---- Palette from a plain snapshot ----
	//
	// Fires once on the snapshot apply pulse and never raises a legacy write
	// event.
	// - A CPC+ snapshot has already written its 12-bit palette through sna_wr.
	//   sna_pal_plain is low and nothing happens here.
	// - A plain SNA has only 5-bit hardware colours. Header bytes 2F-3F are
	//   translated into entries 0..16, always. The reset import skips colour
	//   31, so it cannot be used here.
	// A plain SNA has no field for sprite entries 17..31, and they keep their
	// values.
	input          sna_pal_load,
	input          sna_pal_plain,
	// Hardware colours occupy the low five bits of each header byte; the rest
	// is reserved in the format and deliberately unread.
	input  [135:0] sna_pal_hdr   // header 2F-3F, entry k HW colour at [k*8 +: 5]
);

	//------------------------------------------------------------------
	// Storage
	//------------------------------------------------------------------

	// Sprite pixel RAM: 16 sprites x 256 bytes, low nibble used
	wire [3:0] spr_host_rdata;
	wire [7:0] spr_video_rdata;

	// Sprite attribute registers ([ARNOLD App.1]):
	//   &6000 + 8*n: X low  8 bits
	//   &6001 + 8*n: X high 2 bits (bits 1:0, top 6 bits ignored)
	//   &6002 + 8*n: Y low  8 bits
	//   &6003 + 8*n: Y high 1 bit  (bit 0, top 7 bits ignored)
	//   &6004 + 8*n: magnification (bits 3:0, top 4 bits ignored)
	reg [7:0] spr_x_lo [0:15];
	reg [1:0] spr_x_hi [0:15];
	reg [7:0] spr_y_lo [0:15];
	reg       spr_y_hi [0:15];
	reg [3:0] spr_mag  [0:15];

	// Palette entries 0..31 ([ARNOLD §2.2]), stored as {G[3:0], R[3:0],
	// B[3:0]}
	//   even byte (&6400+2*c): {R[3:0], B[3:0]}
	//   odd  byte (&6401+2*c): {4'b0,   G[3:0]}
	reg [11:0] pal [0:31];
	reg [11:0] pal_r;

	// Control and status registers
	reg [7:0] pri_r;
	reg [7:0] splt_r;
	reg [7:0] sscr_r;
	reg [7:0] ivr_r;
	reg [7:0] ssa_hi_r;
	reg [7:0] ssa_lo_r;
	reg       intack_d;
	reg [2:0] dcsr_flags; // [0]=ch0, [1]=ch1, [2]=ch2
	reg [2:0] dcsr_ena;   // [0]=ch0, [1]=ch1, [2]=ch2

	reg [7:0] sar_lo [0:2];
	reg [7:0] sar_hi [0:2];
	reg [7:0] ppr    [0:2];

	assign pri    = pri_r;
	assign splt   = splt_r;
	assign sscr   = sscr_r;
	assign ivr    = ivr_r;
	assign ssa_hi = ssa_hi_r;
	assign ssa_lo = ssa_lo_r;
	// DCSR: bit 7 = last acknowledge was raster [ASIC-DCSR-B7], bits 6/5/4 =
	// channel 0/1/2 interrupt, bit 3 = DMA execute cycle [ASIC-DMA-EXEC-FLAG],
	// bits 2:0 = channel enables.
	assign snap_dcsr = {intack_raster, dcsr_flags[0], dcsr_flags[1], dcsr_flags[2], dcsr_ena};
	assign dcsr      = {snap_dcsr[6:3], dma_exec, snap_dcsr[2:0]};

	// Page access. eff_addr and eff_data follow the snapshot while sna_wr is
	// high, and the decode below serves CPU reads, CPU writes and snapshot
	// writes. A CPU access cannot coincide with sna_wr: the top level holds the
	// CPU in reset until the snapshot writes have drained, and the T80 keeps
	// its bus strobes high in reset. This module's own reset is not held during
	// the drain, so the writes land.
	wire        eff_cs   = (asic_cs && mem_wr) || sna_wr;
	wire [13:0] eff_addr = sna_wr ? sna_addr : A;
	wire  [7:0] eff_data = sna_wr ? sna_data : D_in;

	// Address decode (page offsets; &4000 stripped)
	//   &4000-&4FFF  sprite pixel RAM          (wsel 00)
	//   &5000-&5FFF  unused                    (wsel 01)
	//   &6000-&607F  sprite registers          (wsel 10, A[11:7]==0)
	//   &6400-&643F  palette                   (wsel 10, A[11:6]==6'h10)
	//   &6800-&680F  raster/interrupt bytes    (wsel 10, A[11:4]==8'h80)
	//   &6C00-&6C0F  DMA registers             (wsel 10, A[11:4]==8'hC0)
	//   rest         unused / unmapped         (open bus on read)
	wire  [1:0] wsel     = eff_addr[13:12];
	wire        r_sprreg = (wsel == 2'b10) && (eff_addr[11:7] == 5'd0);
	wire        r_pal    = (wsel == 2'b10) && (eff_addr[11:6] == 6'h10);
	wire        r_raster = (wsel == 2'b10) && (eff_addr[11:4] == 8'h80);
	wire        r_dma    = (wsel == 2'b10) && (eff_addr[11:4] == 8'hC0);
	// Palette entry: 64 bytes / 2 bytes per entry over &6400-&643F
	wire  [4:0] pal_idx  = eff_addr[5:1];

	// CPU writes to the DMA registers &6C00-&6C0F. Snapshot writes are
	// excluded because they must not raise a SAR strobe, a PPR event or a flag
	// clear. Channel n owns offsets 4n..4n+3: SAR at +0/+1, PPR at +2, +3
	// unused. Offsets C-E are unused and F is DCSR.
	wire       cpu_dma_page = !reset && asic_cs && mem_wr && !sna_wr && r_dma;
	wire [2:0] cpu_dma_chan = {A[3:2] == 2'd2, A[3:2] == 2'd1, A[3:2] == 2'd0};
	wire [2:0] sar_dec = {3{cpu_dma_page && !A[1]}} & cpu_dma_chan;
	wire [2:0] ppr_dec = {3{cpu_dma_page && (A[1:0] == 2'b10)}} & cpu_dma_chan;

	// Register the SAR write strobe with sar_lo/sar_hi. Every DMA input then
	// leaves asic_regs from a flip-flop, and SAR commits on the same clock
	// after /WR as the DCSR enables and PPR.
	reg [2:0] sar_wr_q;
	assign {sar2_wr, sar1_wr, sar0_wr} = sar_wr_q;

	// Each channel releases when its own select drops, so a strobe that moves
	// between channels releases the old one. The release stores the captured
	// byte and raises the event together, so both DMA consumers see one value.
	reg [2:0] ppr_dec_q;
	reg [2:0] ppr_wr_q;
	reg [7:0] ppr_write_data;
	wire [2:0] ppr_release = ppr_dec_q & ~ppr_dec;
	assign {ppr2_wr, ppr1_wr, ppr0_wr} = ppr_wr_q;

	// The DMA may prefetch during /WR, but the CPU data bus feeds only these
	// registers. The DMA samples the settled byte pair, which keeps the bus
	// out of its address compare and adder.
	assign sar0_lo = sar_lo[0];
	assign sar0_hi = sar_hi[0];
	assign ppr0    = ppr[0];
	assign sar1_lo = sar_lo[1];
	assign sar1_hi = sar_hi[1];
	assign ppr1    = ppr[1];
	assign sar2_lo = sar_lo[2];
	assign sar2_hi = sar_hi[2];
	assign ppr2    = ppr[2];
	assign dcsr_ena_out = dcsr_ena;
	assign dma_int_req  = |dcsr_flags;

	//------------------------------------------------------------------
	// Legacy colour translation: [KT] measured values, the same data as
	// asic_video's legacy_colour but in {G,R,B} order. Plain case assignments
	// without local temporaries, because
	// older Verilator (5.020) flags inlined blocking assignments (BLKSEQ).
	function [11:0] legacy_colour_gbr(input [4:0] hw);
		begin
			case (hw)
				5'd00: legacy_colour_gbr = {4'd6,  4'd6,  4'd6 };
				5'd01: legacy_colour_gbr = {4'd6,  4'd6,  4'd6 };
				5'd02: legacy_colour_gbr = {4'd15, 4'd0,  4'd6 };
				5'd03: legacy_colour_gbr = {4'd15, 4'd15, 4'd6 };
				5'd04: legacy_colour_gbr = {4'd0,  4'd0,  4'd6 };
				5'd05: legacy_colour_gbr = {4'd0,  4'd15, 4'd6 };
				5'd06: legacy_colour_gbr = {4'd6,  4'd0,  4'd6 };
				5'd07: legacy_colour_gbr = {4'd6,  4'd15, 4'd6 };
				5'd08: legacy_colour_gbr = {4'd0,  4'd15, 4'd6 };
				5'd09: legacy_colour_gbr = {4'd15, 4'd15, 4'd6 };
				5'd10: legacy_colour_gbr = {4'd15, 4'd15, 4'd0 };
				5'd11: legacy_colour_gbr = {4'd15, 4'd15, 4'd15};
				5'd12: legacy_colour_gbr = {4'd0,  4'd15, 4'd0 };
				5'd13: legacy_colour_gbr = {4'd0,  4'd15, 4'd15};
				5'd14: legacy_colour_gbr = {4'd6,  4'd15, 4'd0 };
				5'd15: legacy_colour_gbr = {4'd6,  4'd15, 4'd15};
				5'd16: legacy_colour_gbr = {4'd0,  4'd0,  4'd6 };
				5'd17: legacy_colour_gbr = {4'd15, 4'd0,  4'd6 };
				5'd18: legacy_colour_gbr = {4'd15, 4'd0,  4'd0 };
				5'd19: legacy_colour_gbr = {4'd15, 4'd0,  4'd15};
				5'd20: legacy_colour_gbr = {4'd0,  4'd0,  4'd0 };
				5'd21: legacy_colour_gbr = {4'd0,  4'd0,  4'd15};
				5'd22: legacy_colour_gbr = {4'd6,  4'd0,  4'd0 };
				5'd23: legacy_colour_gbr = {4'd6,  4'd0,  4'd15};
				5'd24: legacy_colour_gbr = {4'd0,  4'd6,  4'd6 };
				5'd25: legacy_colour_gbr = {4'd15, 4'd6,  4'd6 };
				5'd26: legacy_colour_gbr = {4'd15, 4'd6,  4'd0 };
				5'd27: legacy_colour_gbr = {4'd15, 4'd6,  4'd15};
				5'd28: legacy_colour_gbr = {4'd0,  4'd6,  4'd0 };
				5'd29: legacy_colour_gbr = {4'd0,  4'd6,  4'd15};
				5'd30: legacy_colour_gbr = {4'd6,  4'd6,  4'd0 };
				5'd31: legacy_colour_gbr = {4'd6,  4'd6,  4'd15};
				default: legacy_colour_gbr = 12'h000;
			endcase
		end
	endfunction

	// Reset import pending. Set by reset and by the power-up value, cleared on
	// the first clock after reset once the import below has run.
	reg import_pending;
	integer k;

	// DCSR flags clear when a &6C0F write has a 1 in their bit ([ARNOLD
	// §2.6]). Bit 6 = channel 0, bit 5 = channel 1, bit 4 = channel 2.
	wire       dcsr_w1c_hit = cpu_dma_page && (A[3:0] == 4'hF);
	wire       dcsr_sna_hit = !reset && sna_wr && r_dma && (sna_addr[3:0] == 4'hF);
	wire [2:0] dcsr_w1c_mask = {D_in[4], D_in[5], D_in[6]}; // [2]=ch2, [1]=ch1, [0]=ch0
	// HARDWARE VERIFIED [ASIC-DMA-ENABLE]: three forms of write all start the
	// DMA on the current line at C0=53 and on the next line at C0=54.
	// MODEL LIMIT [ASIC-DMA-ENABLE]: the enables store on the first clock after
	// the strobe, like the ASIC CRTC registers (wr_commit in crtc_type34.v). The
	// phase of the strobe inside the character comes from the T80 model.
	// SAR and PPR have their own sampling boundaries in asic_dma.v.
	reg       dcsr_ena_wr_q;
	reg [2:0] dcsr_ena_d_q;
	wire      dcsr_ena_store = dcsr_ena_wr_q && !dcsr_w1c_hit;
	always @(posedge clk) begin
		if (reset) dcsr_ena_wr_q <= 1'b0;
		else begin
			dcsr_ena_wr_q <= dcsr_w1c_hit;
			if (dcsr_w1c_hit) dcsr_ena_d_q <= D_in[2:0];
		end
	end

	// Arbitrate the flags that were present before the pulse. A DMA INT
	// instruction on this edge can set a flag below but cannot win this
	// acknowledge. Keep the one-hot result, because an empty pulse can share a
	// vector code with DMA2 or DMA0.
	wire       ack_start = intack && !intack_d;
	wire [2:0] dma_winner = dcsr_flags[2] ? 3'b100 :
	                        dcsr_flags[1] ? 3'b010 :
	                        dcsr_flags[0] ? 3'b001 : 3'b000;
	wire       auto_clr_dma = ack_start && !int_pending && !ivr_r[0];

	always @(posedge clk) begin
		if (reset) begin
			pri_r    <= 8'd0;   // reset value 0
			splt_r   <= 8'd0;   // reset value 0
			sscr_r   <= 8'd0;   // reset value 0
			ivr_r    <= 8'b00000001; // bit 0 = 1 at reset
			ssa_hi_r <= 8'd0;
			ssa_lo_r <= 8'd0;
			dcsr_flags <= 3'd0;
			dcsr_ena   <= 3'd0;
			sar_lo[0]<= 8'd0; sar_hi[0] <= 8'd0; ppr[0] <= 8'd0;
			sar_lo[1]<= 8'd0; sar_hi[1] <= 8'd0; ppr[1] <= 8'd0;
			sar_lo[2]<= 8'd0; sar_hi[2] <= 8'd0; ppr[2] <= 8'd0;
			sar_wr_q   <= 3'd0;
			ppr_dec_q  <= 3'd0;
			ppr_wr_q   <= 3'd0;
			for (k = 0; k < 16; k = k + 1) begin
				spr_x_lo[k] <= 8'd0;
				spr_x_hi[k] <= 2'd0;
				spr_y_lo[k] <= 8'd0;
				spr_y_hi[k] <= 1'b0;
				spr_mag[k]  <= 4'd0; // magnification cleared at reset
			end
			// The import below sets entries 0-16 on the first clock after
			// reset. Sprite entries stay 0.
			for (k = 0; k < 32; k = k + 1) pal[k] <= 12'd0;
			import_pending <= 1'b1;
		end
		// Reset dominates page writes. Without this gate a write that
		// coincides with reset could override reset values such as IVR bit 0.
		// HARDWARE VERIFIED [ASIC-DMA-W1C]: a DCSR write that overlaps a DMA
		// INT instruction clears the flag that INT sets.
		// MODEL LIMIT [ASIC-DMA-W1C]: the clear is modelled as active for the
		// whole write strobe.
		if (!reset) begin
			if (dcsr_sna_hit) begin
				dcsr_flags <= {sna_data[4], sna_data[5], sna_data[6]}; // bit 6=ch0, bit 5=ch1, bit 4=ch2
				dcsr_ena   <= sna_data[2:0];
			end
			else begin
				dcsr_flags <= ((dcsr_flags | dma_int_set) &
				              (dcsr_w1c_hit ? ~dcsr_w1c_mask : 3'b111)) &
				              (auto_clr_dma ? ~dma_winner : 3'b111);
				if (dcsr_ena_store)
					dcsr_ena <= (dcsr_ena_d_q & ~dcsr_ena_clr);
				else
					dcsr_ena <= (dcsr_ena & ~dcsr_ena_clr);
			end
		end

		// Commit one PPR event at the end of /WR and store the captured byte
		// with it. Register the SAR strobe on the same clock as sar_lo/sar_hi.
		if (!reset) begin
			sar_wr_q  <= sar_dec;
			ppr_dec_q <= ppr_dec;
			ppr_wr_q  <= ppr_release;
			if (|ppr_dec)
				ppr_write_data <= D_in;
			for (k = 0; k < 3; k = k + 1)
				if (ppr_release[k]) ppr[k] <= ppr_write_data;
		end

		if (!reset && eff_cs) begin
			if (wsel == 2'b10) begin
				if (r_sprreg) begin
					case (eff_addr[2:0])
					3'd0: spr_x_lo[eff_addr[6:3]] <= eff_data;
					3'd1: spr_x_hi[eff_addr[6:3]] <= eff_data[1:0]; // 10-bit signed
					3'd2: spr_y_lo[eff_addr[6:3]] <= eff_data;
					// +3 stores Y high only (see the header)
					3'd3: spr_y_hi[eff_addr[6:3]] <= eff_data[0];   // 9-bit signed
					default: spr_mag[eff_addr[6:3]] <= eff_data[3:0]; // +4..+7 all write magnification
					endcase
				end
				else if (r_pal) begin
					// Low byte: D7-D4 red, D3-D0 blue. High byte: D3-D0 green,
					// D7-D4 ignored.
					if (!eff_addr[0])
						pal[pal_idx][7:0]  <= eff_data;
					else
						pal[pal_idx][11:8] <= eff_data[3:0];
				end
				else if (r_raster) begin
					case (eff_addr[3:0])
					4'h0: pri_r    <= eff_data;
					4'h1: splt_r   <= eff_data;
					4'h2: ssa_hi_r <= eff_data;
					4'h3: ssa_lo_r <= eff_data;
					4'h4: sscr_r   <= eff_data;
					4'h5: ivr_r    <= eff_data;
					default: ; // &6806/&6807: writes have no effect
					endcase
				end
				else if (r_dma) begin
					case (eff_addr[3:0])
					4'h0: sar_lo[0] <= eff_data;
					4'h1: sar_hi[0] <= eff_data;
					4'h2: if (sna_wr) ppr[0] <= eff_data;
					4'h4: sar_lo[1] <= eff_data;
					4'h5: sar_hi[1] <= eff_data;
					4'h6: if (sna_wr) ppr[1] <= eff_data;
					4'h8: sar_lo[2] <= eff_data;
					4'h9: sar_hi[2] <= eff_data;
					4'hA: if (sna_wr) ppr[2] <= eff_data;
					default: ; // PPR writes and DCSR are stored above
					endcase
				end
			end
			// wsel 01/11 (&5000 / &7000): writes ignored
		end

		// Reset import: on the first clock after reset, translate the current
		// Gate Array colours into entries 0-16.
		// The order of the blocks sets the priority. The import wins over a
		// page write on the same edge. A legacy write on the same edge wins
		// over the import, because its colour is newer.
		// A retained colour 31 is not imported: its entry stays 0, not 66F.
		if (!reset && import_pending) begin
			for (k = 0; k < 16; k = k + 1)
				if (leg_inkr[k*5 +: 5] != 5'd31)
					pal[k] <= legacy_colour_gbr(leg_inkr[k*5 +: 5]);
			if (leg_border != 5'd31)
				pal[16] <= legacy_colour_gbr(leg_border);
			import_pending <= 1'b0;
		end

		// Accepted legacy PENR/INKR write ([ARNOLD §2.2] secondary port):
		// translate the colour into entries 0-16. It is outside the asic_cs
		// gate because it arrives through I/O port &7Fxx. If it falls on the
		// same edge as a CPU palette write, the legacy write wins; the sources
		// give no rule for that case.
		if (!reset && leg_pal_wr && leg_pal_addr <= 5'd16) begin
			pal[leg_pal_addr] <= legacy_colour_gbr(leg_pal_data);
		end

		// Plain-snapshot palette. It is last because the restored value is
		// final. No legacy write can coincide with it, since the CPU clock
		// enable is still held.
		if (!reset && sna_pal_load && sna_pal_plain) begin
			for (k = 0; k < 17; k = k + 1)
				pal[k] <= legacy_colour_gbr(sna_pal_hdr[k*8 +: 5]);
		end
	end

	//------------------------------------------------------------------
	// Reads ([ARNOLD App.1], [KT]). FF when nothing answers.
	//------------------------------------------------------------------

	reg [7:0] rdata;
	reg       renable; // 0 = write-only or unmapped, contribute FF

	// Sprite position read-back ([KT]):
	//   X high byte: FF if the two bits are 11, else the two bits
	//   Y high byte: FF if the bit is 1, else 0
	function [7:0] xhi_read(input [1:0] v);
		xhi_read = (v == 2'b11) ? 8'hFF : {6'd0, v};
	endfunction
	function [7:0] yhi_read(input v);
		yhi_read = v ? 8'hFF : 8'd0;
	endfunction

	always @(*) begin
		rdata   = 8'hFF;
		renable = 1'b0;
		if (asic_cs && mem_rd) begin
			if (wsel == 2'b00) begin
				// Sprite pixel RAM reads return the written value & &0F.
				rdata   = {4'h0, spr_host_rdata};
				renable = 1'b1;
			end
			else if (wsel == 2'b10) begin
				if (r_sprreg) begin
					case (eff_addr[2:0])
					// +4..+7 read as +0..+3. Magnification is write-only.
					3'd0, 3'd4: begin rdata = spr_x_lo[eff_addr[6:3]]; renable = 1'b1; end
					3'd1, 3'd5: begin rdata = xhi_read(spr_x_hi[eff_addr[6:3]]); renable = 1'b1; end
					3'd2, 3'd6: begin rdata = spr_y_lo[eff_addr[6:3]]; renable = 1'b1; end
					3'd3, 3'd7: begin rdata = yhi_read(spr_y_hi[eff_addr[6:3]]); renable = 1'b1; end
					endcase
				end
				else if (r_pal) begin
					// Even byte: red, blue. Odd byte: green, with the top
					// nibble 0.
					rdata   = eff_addr[0] ? {4'h0, pal[pal_idx][11:8]} : pal[pal_idx][7:0];
					renable = 1'b1;
				end
				else if (r_dma) begin
					// DCSR reads across all of &6C00-&6C0F. SAR and PPR are
					// not readable.
					rdata   = dcsr;
					renable = 1'b1;
				end
				else if (r_raster && eff_addr[3]) begin
					// Analogue inputs &6808-&680F, fixed at their default
					// readings: 0 at +5 and +7, 3F elsewhere
					rdata   = (eff_addr[2] && eff_addr[0]) ? 8'h00 : 8'h3F;
					renable = 1'b1;
				end
				// &6800-&6807 are write-only, so reads see the open bus.
			end
			// wsel 01/11: unmapped, open bus
		end
	end

	assign D_out = rdata | {8{~renable}};
	assign read_driven = renable;
	assign pal_rdata = pal_r;

	// Vector byte: (IVR & &F8) | source. The source is 6 for raster, then 0, 2
	// and 4 for DMA channels 2, 1 and 0 ([ARNOLD §2.7]). It is sampled on the
	// first clock of the acknowledge and held, because INT_N rises one clock
	// into the cycle and the Z80 reads the byte at the end.
	// HARDWARE VERIFIED [ASIC-VECTOR-EMPTY]: a second acknowledge pulse in the
	// same M1 with no request pending returns source 4.
	// MODEL LIMIT [ASIC-VECTOR-EMPTY]: any other acknowledge with no request
	// pending has no documented value, and the RTL returns source 0.
	reg ack_seen;
	reg [2:0] ack_src;
	always @(posedge clk) begin
		if (reset) begin
			intack_d <= 1'b0;
			ack_src  <= 3'd0;
			ack_seen <= 1'b0;
		end
		else begin
			intack_d <= intack;
			if (!intack_m1) ack_seen <= 1'b0;
			if (ack_start) begin
				ack_seen <= 1'b1;
				if (int_pending)
					ack_src <= 3'b110;
				else if (|dma_winner)
					ack_src <= {dma_winner[0], dma_winner[1], 1'b0}; // DMA2→000, DMA1→010, DMA0→100
				else
					ack_src <= ack_seen && intack_m1 ? 3'b100 : 3'b000;
			end
		end
	end

	wire [7:0] vec_src = ivr_r & 8'hF8;
	assign vec_byte  = vec_src | {5'd0, ack_src};
	assign vec_valid = intack;

	// Video-side read port, registered and independent of the CPU port.
	always @(posedge clk) begin
		if (reset) pal_r <= 12'd0;
		else       pal_r <= pal[pal_raddr];
	end

	//------------------------------------------------------------------
	// Sprite services
	//
	// Row fetch: a registered read of plus_sprite_ram. A CPU read has
	// priority. The refused request gets no ACK, and the engine holds REQ
	// until it is served.
	//------------------------------------------------------------------
	wire sprq_grant = sprq_req && !(asic_cs && mem_rd);


	assign spr_video_rdata = 8'd0;
	assign spr_host_rdata = spr_rd_data;
	always @(posedge clk) snap_spr_rdata <= 8'd0;

	assign sprq_data = spr_video_rdata;

	always @(posedge clk) begin
		if (reset) begin
			sprq_ack  <= 1'b0;
		end
		else begin
			sprq_ack  <= sprq_grant;
		end
	end

	// Any CPU cycle inside the sprite images (&4000-&4FFF), read or write
	assign spr_acc_en   = asic_cs && (mem_rd || mem_wr) && (wsel == 2'b00);
	assign spr_acc_idx  = A[11:8];
	assign spr_wr_en    = eff_cs && (wsel == 2'b00);
	assign spr_wr_addr  = eff_addr[11:0];
	assign spr_attr_wr  = eff_cs && r_sprreg;
	assign spr_wr_data  = eff_data[3:0];

	// Live attribute and palette views for the sprite engine
	genvar gi;
	generate
		for (gi = 0; gi < 16; gi = gi + 1) begin: g_sprview
			assign spr_x_view[gi*10 +: 10] = {spr_x_hi[gi], spr_x_lo[gi]};
			assign spr_y_view[gi*9  +: 9 ] = {spr_y_hi[gi], spr_y_lo[gi]};
			assign spr_mag_view[gi*4 +: 4] = spr_mag[gi];
		end
		for (gi = 0; gi < 32; gi = gi + 1) begin: g_snap_pal
			assign snap_pal[gi*12 +: 12] = pal[gi];
		end
		for (gi = 0; gi < 15; gi = gi + 1) begin: g_sprpal
			assign spr_pal_view[gi*12 +: 12] = pal[17 + gi];
		end
	endgenerate

	// Quartus maps these synthesizable initial values to FPGA power-up
	// state. The reset branch above defines the simulated values. The
	// import-pending value matches it, so a power-up without a reset still
	// runs the import.
	initial begin
		pri_r = 8'd0; splt_r = 8'd0; sscr_r = 8'd0;
		ivr_r = 8'b00000001; ssa_hi_r = 8'd0; ssa_lo_r = 8'd0;
		dcsr_flags = 3'd0; dcsr_ena = 3'd0;
		import_pending = 1'b1;
		pal_r = 12'd0;
		sar_wr_q = 3'd0;
		ppr_dec_q = 3'd0;
		ppr_wr_q = 3'd0;
	end

endmodule
