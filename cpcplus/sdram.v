//
// sdram.v
//
// sdram controller implementation for Calypso (Winbond W9864G6JT, 8 MB)
// Copyright (c) 2018 Sorgelig
//
// Based on sdram module by Till Harbaum
// 
// This source file is free software: you can redistribute it and/or modify 
// it under the terms of the GNU General Public License as published 
// by the Free Software Foundation, either version 3 of the License, or 
// (at your option) any later version. 
// 
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
// 
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>. 
//

module sdram
(

	// interface to the MT48LC16M16 chip
	inout      [15:0] SDRAM_DQ,   // 16 bit bidirectional data bus
	output reg [11:0] SDRAM_A,    // 12 bit multiplexed address bus
	output reg        SDRAM_DQML, // byte mask
	output reg        SDRAM_DQMH, // byte mask
	output reg  [1:0] SDRAM_BA,   // two banks
	output            SDRAM_nCS,  // a single chip select
	output            SDRAM_nWE,  // write enable
	output            SDRAM_nRAS, // row address select
	output            SDRAM_nCAS, // columns address select
	output            SDRAM_CKE,

	// cpu/chipset interface
	input             init,			// init signal after FPGA config to initialize RAM
	output reg        ready = 0,		// clients admitted in the next slot; stable from q7 through q0
	input             clk,			// 64 MHz
	input             clkref,		// reference clock to sync to
	
	input       [1:0] bank,
	input       [7:0] din,			// data input from chipset/cpu
	output      [7:0] dout,			// data output to chipset/cpu
	input      [22:0] addr,       // 25 bit byte address
	input             oe,         // cpu/chipset requests read
	input             we,         // cpu/chipset requests write

	// Held cartridge request interface. The requester keeps every input
	// stable until cart_ack. A request may remain asserted for the next
	// transaction, provided its fields change only after the acknowledge.
	input             cart_req,
	input             cart_wr,
	input       [1:0] cart_bank,
	input      [22:0] cart_addr,
	input       [7:0] cart_din,
	output      [7:0] cart_dout,
	output reg        cart_ack,
	// One-clock pulse on the arbitration edge that admits the held cartridge
	// request. Once q is locked to clkref (both have an 8-clock period, so the
	// resync only lands on q == 7) the slot runs to completion without
	// preemption: cart_dout and cart_ack follow STATE_READ - STATE_IDLE clocks
	// later. q has no reset; the first resync after configuration can cut one
	// slot short, long before any CPU cartridge cycle.
	output reg        cart_grant,

	output reg [15:0] vram_dout,
	input      [22:0] vram_addr,
	input       [1:0] vram_bank,
	// vram_dout holds the current {vram_bank, vram_addr} word: the last
	// admitted video read was for it, has completed, and no write has
	// invalidated it since. Plus DMA waits on this for a late-selected word.
	output            vram_ready,

	input      [22:0] tape_addr,
	input       [7:0] tape_din,
	output reg  [7:0] tape_dout,

	input             tape_wr,
	output reg        tape_wr_ack,

	input             tape_rd,
	output reg        tape_rd_ack
);

assign SDRAM_CKE = 1;
assign SDRAM_nCS = 0;

reg [7:0] ram_dout;
assign dout = (oe | we) ? ram_dout : 8'hFF;
// no burst configured
localparam RASCAS_DELAY   = 3'd2;   // tRCD=20ns -> 2 cycles@64MHz
localparam BURST_LENGTH   = 3'b000; // 000=1, 001=2, 010=4, 011=8
localparam ACCESS_TYPE    = 1'b0;   // 0=sequential, 1=interleaved
localparam CAS_LATENCY    = 3'd2;   // 2/3 allowed
localparam OP_MODE        = 2'b00;  // only 00 (standard operation) allowed
localparam NO_WRITE_BURST = 1'b1;   // 0= write burst enabled, 1=only single access write

localparam MODE = { 2'b00, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH}; 

localparam STATE_IDLE  = 3'd0;   // first state in cycle
localparam STATE_START = 3'd1;   // state in which a new command can be started
localparam STATE_CONT  = STATE_START + RASCAS_DELAY; // 3 command can be continued
localparam STATE_READ  = STATE_CONT + CAS_LATENCY + 3'd1; // 6
localparam STATE_READY = STATE_READ + 3'd1; // 7
localparam STATE_LAST  = 3'd7;   // last state in cycle

reg  [2:0] q;
reg [22:0] a;
reg        wr;
reg        ram_req=0;
reg        vram_req=0;
reg        tape_req=0;
reg        cart_active=0;
initial cart_grant = 0;
reg  [1:0] active_bank;
reg [22:1] vram_cached_addr;
reg  [1:0] vram_cached_bank;
reg        vram_cached_valid = 0;
// vram_req stays set from admission until the IDLE after READY, so a clear
// vram_req means the cached address's read has landed in vram_dout.
assign vram_ready = vram_cached_valid && !vram_req &&
                    (vram_cached_bank == vram_bank) &&
                    (vram_cached_addr == vram_addr[22:1]);
reg  [7:0] cart_write_data;
reg  [7:0] tape_write_data;
reg  [5:0] cart_grants_since_refresh=0;
reg        refresh_due=0;

// Four banks of 2 MB: RAM in bank 0 from 0x020000, the cartridge in bank 3 at
// 0x080000 (plus_cartridge_memory) and the tape in bank 2.
localparam  [1:0] TAPE_BANK = 2'b10;
localparam [22:0] TAPE_BASE = 23'h000000;

// Physical destination of a tape access: logical queue address relocated
// into the reserved tape region (TAPE_BANK + TAPE_BASE).
wire [22:0] tape_phys_addr = tape_addr + TAPE_BASE;

localparam MODE_NORMAL = 3'd0;
localparam MODE_RESET  = 3'd1;
localparam MODE_LDM    = 3'd2;
localparam MODE_PRE    = 3'd3;
localparam MODE_REF    = 3'd4;

// AS4C32M16SB Rev 1.4 p23 note 11 and MT48LC16M16A2 Rev W p44.
// At 64 MHz the first 2043 eight-clock slots exceed 200 us. One
// slot between commands covers tRP, tRFC and tMRD. XS / XS-DS
// strap CKE high. We can only control the post-lock NOP interval.
localparam INIT_SLOTS = 11'd2047;
reg  [2:0] mode = MODE_RESET;
reg [10:0] init_slots = INIT_SLOTS;
reg        init_old = 0;

// access manager
always @(posedge clk) begin
	reg old_rd, old_we, old_ref;

	old_rd<=oe;
	old_we<=we;
	old_ref<=clkref;
	cart_grant <= 0;

	if(!ready) begin
		vram_cached_valid <= 0;
	end

	if(q==STATE_IDLE) begin
		ram_req <= 0;
		vram_req <= 0;
		tape_req <= 0;
		cart_active <= 0;
		wr <= 0;

		// No client is admitted during the complete SDRAM initialization
		// sequence. With no admitted client a normal-mode slot is refresh.
		if(ready &&
		   ((~old_rd & oe) | (~old_we & we))) begin
			ram_req <= 1;
			wr <= we;
			a <= addr;
			active_bank <= bank;
			if(we && vram_cached_valid && (bank == vram_cached_bank) &&
			   (addr[22:1] == vram_cached_addr)) begin
				vram_cached_valid <= 0;
			end
		end
		// A due refresh outranks every new client except the edge-triggered
		// main port. Keeping refresh_due set across a main grant makes that
		// exception bounded rather than losing the refresh obligation.
		else if(ready &&
		        refresh_due) begin
			refresh_due <= 0;
			cart_grants_since_refresh <= 0;
		end
		else if(ready && cart_req) begin
			cart_active <= 1;
			cart_grant <= 1;
			wr <= cart_wr;
			a <= cart_addr;
			active_bank <= cart_bank;
			cart_write_data <= cart_din;
			if(cart_wr && vram_cached_valid && (cart_bank == vram_cached_bank) &&
			   (cart_addr[22:1] == vram_cached_addr)) begin
				vram_cached_valid <= 0;
			end
			if(cart_grants_since_refresh == 6'd31) begin
				cart_grants_since_refresh <= 6'd32;
				refresh_due <= 1;
			end
			else cart_grants_since_refresh <= cart_grants_since_refresh + 1'd1;
		end
		else if(ready &&
		        (tape_rd | tape_wr)) begin
			tape_req <= 1;
			wr <= tape_wr;
			a <= tape_phys_addr;
			// B8-7: latch the accepted payload with the address. The write
			// data stage runs three clocks after admission; sampling live
			// tape_din there lets a next payload corrupt a duplicate or a
			// still-queued byte.
			tape_write_data <= tape_din;
			active_bank <= TAPE_BANK;
			if(tape_wr && vram_cached_valid && (TAPE_BANK == vram_cached_bank) &&
			   (tape_phys_addr[22:1] == vram_cached_addr)) begin
				vram_cached_valid <= 0;
			end
		end
		else if(ready &&
		        (!vram_cached_valid || (vram_cached_bank != vram_bank) ||
		         (vram_cached_addr != vram_addr[22:1]))) begin
			vram_req <= 1;
			vram_cached_valid <= 1;
			vram_cached_bank <= vram_bank;
			vram_cached_addr <= vram_addr[22:1];
			active_bank <= vram_bank;
			a <= vram_addr;
		end
		else if(mode == MODE_NORMAL) begin
			// This is the ordinary idle-slot refresh path.
			refresh_due <= 0;
			cart_grants_since_refresh <= 0;
		end
	end

	q <= q + 3'd1;
	if(~old_ref & clkref) q <= 0;
end

// Initialization
always @(posedge clk) begin
	init_old <= init;

	// Admission changes one clock before the slot boundary. A requester that
	// launches on clkref (q7) therefore sees the value q0 arbitration uses.
	// Loss of PLL lock after that point closes the following slot.
	if(q == STATE_READ)
		ready <= (mode == MODE_NORMAL) && (init_slots == 0) && !init && !init_old;

	// Wait for a stable clock before issuing initialization commands.
	// An open slot keeps its mode so its admitted transfer completes.
	if(init || init_old) begin
		init_slots <= INIT_SLOTS;
		if(q == STATE_LAST && !ready) mode <= MODE_RESET;
	end
	else if(q == STATE_LAST) begin
		if(init_slots != 0) begin
			init_slots <= init_slots - 1'd1;
			case (init_slots)
				4:       mode <= MODE_PRE;
				3, 2:    mode <= MODE_REF;
				1:       mode <= MODE_LDM;
				default: mode <= MODE_RESET;
			endcase
		end
		else mode <= MODE_NORMAL;
	end
end

localparam CMD_NOP             = 3'b111;
localparam CMD_ACTIVE          = 3'b011;
localparam CMD_READ            = 3'b101;
localparam CMD_WRITE           = 3'b100;
localparam CMD_BURST_TERMINATE = 3'b110;
localparam CMD_PRECHARGE       = 3'b010;
localparam CMD_AUTO_REFRESH    = 3'b001;
localparam CMD_LOAD_MODE       = 3'b000;

reg [15:0] sdram_dq_out;
reg        sdram_dq_oe = 0;

assign SDRAM_DQ = sdram_dq_oe ? sdram_dq_out : 16'hzzzz;

// Share the fast DQ input registers across all read clients.
// The latched address stays valid through READY. Cartridge clients
// sample the selected byte only on a read acknowledgement.
reg [15:0] data;
assign cart_dout = a[0] ? data[15:8] : data[7:0];

wire slot_active = ram_req | vram_req | tape_req | cart_active;

// Register command and address together. A10 selects all banks during
// precharge and auto-precharge on column accesses.
reg [2:0] command = CMD_NOP;
initial {SDRAM_DQMH, SDRAM_DQML} = 2'b11;
assign {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = command;

always @(posedge clk) begin
	command <= CMD_NOP;
	SDRAM_A <= 12'd0;
	{SDRAM_DQMH, SDRAM_DQML} <= (mode == MODE_NORMAL) ? 2'b00 : 2'b11;
	case ({mode, q})
		{MODE_PRE, STATE_START}: begin
			command <= CMD_PRECHARGE;
			SDRAM_A <= 12'h400;
		end
		{MODE_REF, STATE_START}: command <= CMD_AUTO_REFRESH;
		{MODE_LDM, STATE_START}: begin
			command <= CMD_LOAD_MODE;
			SDRAM_A <= MODE;
		end
		{MODE_NORMAL, STATE_START}: begin
			command <= slot_active ? CMD_ACTIVE : CMD_AUTO_REFRESH;
			if(slot_active) SDRAM_A <= a[20:9];
		end
		{MODE_NORMAL, STATE_CONT}: if(slot_active) begin
			command <= wr ? CMD_WRITE : CMD_READ;
			SDRAM_A <= {4'b0100, a[8:1]};
			{SDRAM_DQMH, SDRAM_DQML} <= {~a[0] & wr, a[0] & wr};
		end
		default: ;
	endcase

	// Hold off initialization and refresh if init returns mid-slot,
	// but let an admitted transfer complete.
	if((init || init_old) && !slot_active) command <= CMD_NOP;

	if(q == STATE_START) begin
		SDRAM_BA <= (mode == MODE_NORMAL) ? active_bank : 2'b00;
		if(ram_req & wr) ram_dout <= din;
	end

	data <= SDRAM_DQ;
	sdram_dq_oe <= 0;
	if(q == STATE_CONT && wr) begin
		sdram_dq_out <= tape_req ? {tape_write_data, tape_write_data} :
		                cart_active ? {cart_write_data, cart_write_data} : {din, din};
		sdram_dq_oe <= 1;
	end

	tape_wr_ack	<= 0;
	cart_ack <= 0;
	// Raise acknowledge for the complete READY phase. Read data is sampled
	// on the edge entering READY, so a synchronous requester consumes the
	// acknowledge and may update a still-held request before the next IDLE
	// arbitration edge. This avoids re-granting the old request.
	if(q == STATE_READ && cart_active) cart_ack <= 1;
	// B8-7: the tape producer is synchronous like the cartridge client, so
	// a tape write acknowledges at STATE_READ too. The next IDLE edge then
	// sees the cleared request instead of re-admitting the completed write.
	// Tape reads keep their READY toggle/data timing.
	if(q == STATE_READ && tape_req && wr) tape_wr_ack <= 1;
	if (q == STATE_READY) begin
		if (~wr & ram_req) ram_dout <= a[0] ? data[15:8] : data[7:0];
		else if (vram_req) vram_dout<=data;
		else if (~wr & tape_req) tape_dout <= a[0] ? data[15:8] : data[7:0];
		if(tape_req && !wr) tape_rd_ack <= ~tape_rd_ack;
	end
end

endmodule
