//
// sdram_ql.sv
//
// SDRAM controller for the QL on the MiST family (one 16-bit chip, 84 MHz, CAS latency 2).
//
// Calypso: addresses for the W9864G6JT (4096 rows, 256 columns)
//
// Every operation takes 8 clocks (95 ns): activate, one or two reads (or a write) with
// auto-precharge. The clients, by priority:
//   - refresh, each time that "refresh" pulses
//   - video: one word each 64 clocks at most, for the zx8301
//   - aux: ROM and microdrive downloads, and the microdrive reads
//   - CPU: a one word write buffer, and reads of two words. The second one stays in a small
//     cache for the next access of the 68000 (as in the controller of Marcel Kilgus for
//     the MiSTer core, whose bus interface is kept)
//
// SDRAM_CLK is clk inverted (DDIO register of the pin, in the top). The data of the chip is
// taken with clk_cap (clk + 7.5 ns) and passed to clk.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.
//
module sdram_ql
(
	inout  [15:0]     SDRAM_DQ,
	output reg [12:0] SDRAM_A,
	output reg        SDRAM_DQMH,
	output reg        SDRAM_DQML,
	output reg [1:0]  SDRAM_BA,
	output            SDRAM_nCS,
	output            SDRAM_nWE,
	output            SDRAM_nRAS,
	output            SDRAM_nCAS,

	input             init,
	input             clk,
	input             clk_cap,
	input             refresh,      // a pulse at least each 7.8 us
	output reg        ready = 1'b0, // the start-up sequence is over

	// CPU: "rd"/"wr" while the cycle lasts, "ds" when the data and the strobes are good.
	// a = word address
	input      [21:0] cpu_a,
	input      [15:0] cpu_d,
	input             cpu_rd,
	input             cpu_wr,
	input       [1:0] cpu_ds,       // upper, lower
	output reg [15:0] cpu_q,
	output reg        cpu_dtack = 1'b0,

	// video: a change of vid_req asks for a word
	input      [21:0] vid_a,
	input             vid_req,
	output reg [15:0] vid_q,

	// aux: a change of aux_req asks for an access; it is done when aux_ack is equal to it
	input      [21:0] aux_a,
	input      [15:0] aux_d,
	input             aux_we,
	input             aux_req,
	output reg        aux_ack = 1'b0,
	output reg [15:0] aux_q
);

localparam [12:0] MODE = 13'b000_1_00_010_0_000; // single writes, CL 2, burst 1

localparam [3:0]
	CMD_NOP       = 4'b0111,
	CMD_ACTIVE    = 4'b0011,
	CMD_READ      = 4'b0101,
	CMD_WRITE     = 4'b0100,
	CMD_PRECHARGE = 4'b0010,
	CMD_REFRESH   = 4'b0001,
	CMD_MODE      = 4'b0000;

reg [3:0] cmd = CMD_NOP;
assign {SDRAM_nCS, SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = cmd;

reg [15:0] dq_out;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;

reg [15:0] dq_cap, dq_r;
always @(posedge clk_cap) dq_cap <= SDRAM_DQ;
always @(posedge clk)     dq_r   <= dq_cap;

localparam [2:0] OP_NONE = 3'd0, OP_REF = 3'd1, OP_VID = 3'd2, OP_AUX = 3'd3,
                 OP_CPUR = 3'd4, OP_CPUW = 3'd5;

reg  [2:0] op = OP_NONE;
reg  [2:0] t  = 3'd0;
reg [14:0] start = 15'd0;           // start-up: 200 us, precharge, 8 refresh, mode
reg        ref_pend = 1'b0;
reg        vid_ack = 1'b0, aux_req_op = 1'b0;

reg  [7:0] col;
reg        op_we;
reg [15:0] op_d;
reg  [1:0] op_dqm;

// write buffer
reg        wb_full = 1'b0, wb_wait = 1'b0;
reg [21:0] wb_a;
reg [15:0] wb_d;
reg  [1:0] wb_ds;

// the second word of the last read
reg        cache_ok = 1'b0;
reg [21:0] cache_a;
reg [15:0] cache_d;

wire vid_pend = vid_req ^ vid_ack;
wire aux_pend = aux_req ^ aux_ack;

always @(posedge clk) begin
	cmd   <= CMD_NOP;
	dq_oe <= 1'b0;

	if (init) begin
		start    <= 15'd0;
		ready    <= 1'b0;
		op       <= OP_NONE;
		t        <= 3'd0;
		wb_full  <= 1'b0;
		wb_wait  <= 1'b0;
		cache_ok <= 1'b0;
		cpu_dtack<= 1'b0;
		vid_ack  <= vid_req;
		aux_ack  <= aux_req;
		SDRAM_A  <= 13'd0;
		SDRAM_BA <= 2'd0;
		{SDRAM_DQMH, SDRAM_DQML} <= 2'b11;
	end else if (!ready) begin
		start   <= start + 15'd1;
		vid_ack <= vid_req;
		if (start[14:4] == 11'd1280 && start[3:0] == 4'd0) begin      // 243 us
			cmd <= CMD_PRECHARGE;
			SDRAM_A <= 13'h0400;
		end
		if (start[14:4] > 11'd1280 && start[14:4] <= 11'd1288 && start[3:0] == 4'd0)
			cmd <= CMD_REFRESH;
		if (start[14:4] == 11'd1289 && start[3:0] == 4'd0) begin
			cmd <= CMD_MODE;
			SDRAM_A <= MODE;
		end
		if (start[14:4] == 11'd1290) ready <= 1'b1;
	end else begin
		if (refresh) ref_pend <= 1'b1;

		// ---------------- bus of the CPU
		if (!cpu_rd && !cpu_wr) cpu_dtack <= 1'b0;

		if (cpu_wr && !cpu_dtack && !wb_full && !wb_wait) begin
			cpu_dtack <= 1'b1;          // no wait states: the data comes later
			wb_wait   <= 1'b1;
		end
		if (wb_wait) begin
			if (|cpu_ds) begin
				wb_a    <= cpu_a;
				wb_d    <= cpu_d;
				wb_ds   <= cpu_ds;
				wb_full <= 1'b1;
				wb_wait <= 1'b0;
				if (cache_a == cpu_a) cache_ok <= 1'b0;
			end else if (!cpu_wr) wb_wait <= 1'b0;
		end

		// ---------------- operations
		if (t != 3'd0) t <= t + 3'd1;

		case (t)
		3'd0: begin
			op <= OP_NONE;
			{SDRAM_DQMH, SDRAM_DQML} <= 2'b11;
			if (vid_pend) begin
				op <= OP_VID;  t <= 3'd1;  cmd <= CMD_ACTIVE;
				{SDRAM_BA, SDRAM_A[11:0], col} <= vid_a;
				op_we <= 1'b0;
				vid_ack <= vid_req;
			end else if (ref_pend) begin
				op <= OP_REF;  t <= 3'd1;  cmd <= CMD_REFRESH;
				op_we <= 1'b0;
				ref_pend <= refresh;
			end else if (aux_pend) begin
				op <= OP_AUX;  t <= 3'd1;  cmd <= CMD_ACTIVE;
				{SDRAM_BA, SDRAM_A[11:0], col} <= aux_a;
				op_we <= aux_we;  op_d <= aux_d;  op_dqm <= 2'b00;
				aux_req_op <= aux_req;
				if (aux_we) cache_ok <= 1'b0;
			end else if (wb_full) begin
				op <= OP_CPUW;  t <= 3'd1;  cmd <= CMD_ACTIVE;
				{SDRAM_BA, SDRAM_A[11:0], col} <= wb_a;
				op_we <= 1'b1;  op_d <= wb_d;  op_dqm <= ~wb_ds;
				wb_full <= 1'b0;
			end else if (cpu_rd && !cpu_dtack) begin
				if (cache_ok && cache_a == cpu_a) begin
					cpu_q     <= cache_d;
					cpu_dtack <= 1'b1;
				end else begin
					op <= OP_CPUR;  t <= 3'd1;  cmd <= CMD_ACTIVE;
					{SDRAM_BA, SDRAM_A[11:0], col} <= cpu_a;
					op_we    <= 1'b0;
					cache_ok <= 1'b0;
					cache_a  <= {cpu_a[21:8], cpu_a[7:0] + 8'd1};
				end
			end
		end

		3'd2: if (op != OP_REF) begin
			SDRAM_A <= {5'b00000, col};                 // A10 = 1: auto-precharge
			SDRAM_A[10] <= (op != OP_CPUR);
			{SDRAM_DQMH, SDRAM_DQML} <= op_we ? op_dqm : 2'b00;
			cmd    <= op_we ? CMD_WRITE : CMD_READ;
			dq_oe  <= op_we;
			dq_out <= op_d;
		end

		3'd3: if (op == OP_CPUR) begin
			SDRAM_A <= {5'b00100, cache_a[7:0]};
			cmd     <= CMD_READ;
		end

		3'd4: {SDRAM_DQMH, SDRAM_DQML} <= 2'b11;

		3'd6: begin
			if (op == OP_CPUR) begin
				cpu_q <= dq_r;
				if (cpu_rd) cpu_dtack <= 1'b1;
			end
			if (op == OP_VID) vid_q <= dq_r;
			if (op == OP_AUX) begin
				aux_q   <= dq_r;
				aux_ack <= aux_req_op;
			end
		end

		3'd7: if (op == OP_CPUR) begin
			cache_d  <= dq_r;
			cache_ok <= 1'b1;
		end

		default: ;
		endcase
	end
end

endmodule
