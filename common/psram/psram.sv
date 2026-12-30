//============================================================================
//  QPI PSRAM controller for the Calypso powerpack
//  (ESP-PSRAM64H / APS6404L, 8 MB). See readme.md in this folder.
//
//  - 16-bit bus, byte address, byte lanes (wtbt); rd/we start an operation
//    on their rising edge, ready is high when the controller is idle and
//    dout holds the last word read.
//  - Every timing is fixed and works from about 25 to 144 MHz (checked on
//    the board with psram-explorer from 72 to 144 MHz, and this controller
//    in psram-test at 108 MHz, 40 random-data passes):
//    - PSRAM_CLK is clk inverted, forwarded by an ALTDDIO_OUT: the chip
//      samples SIO and CE# half a period after the FPGA changes them.
//    - SIO and CE# leave from the I/O cell registers, built one clock earlier
//      in the fabric (the state machine has a whole clock at any speed).
//    - Read nibble j leaves the chip after the PSRAM_CLK falling edge of
//      cycle 14 + j and is captured by the I/O cell register on the next
//      rising edge of clk (one period later). The board's read window is
//      about 5.3 ns to T + 3.4 ns after that clk edge, so one period is
//      inside it up to ~144 MHz with a few ns of hold.
//  - SIO is driven whenever the chip does not drive it. In the read wait
//    cycles it is driven to 0000 and released one cycle before the chip
//    drives the first nibble: the chip reads SIO there, and a floating bus
//    gives data dependent read errors (powerpack, 86-117 MHz); 1111 makes
//    every read fail.
//  - MAX_BURST > 1 adds burst reads: rlen words from addr with CE# low all the
//    time, one dvalid pulse per word. The burst must stay inside a 1 KB page
//    of the chip. With MAX_BURST = 1 (default) rlen is ignored.
//  - CE# stays high at least CE_HIGH clocks (tCPH = 18 ns, 3 clocks at
//    least: 1 clock fails after some passes at 108 MHz).
//  - Start-up: 150 us wait, QPI-format reset (a previous core may have left
//    the chip in QPI mode), SPI reset, enter QPI mode.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module psram #(
    parameter MHZ = 108,                    // clk frequency: start-up wait, CE_HIGH
    parameter CE_HIGH = 0,                  // CE# high clocks; 0: from MHZ (>= 3)
    parameter CAPTURE = 0,                  // read capture: 0 one period after the
                                            // launching edge, 1 one and a half
    parameter MAX_BURST = 1,                // words per read: 1, or up to 64 with rlen
    parameter WR_WORDS = 1,                 // words per write (1 to 8), all of them with wtbt 11
    parameter STOP_CLK = 0                  // 1: PSRAM_CLK only runs while CE# is low
)(
    input             clk,
    input             init,                 // reset while high, then start-up

    output            PSRAM_CLK,
    inout       [3:0] PSRAM_SIO,
    output            PSRAM_CE,

    input      [22:0] addr,                 // byte address
    input [16*WR_WORDS-1:0] din,            // the first word in the low bits
    output reg [15:0] dout,
    input       [1:0] wtbt,                 // 11 word, 01 low byte (even), 10 high byte (odd),
                                            // 00 byte at addr on din/dout[7:0]
    input             rd,                   // rising edge: read
    input             we,                   // rising edge: write
    output reg        ready = 1'b0,         // idle; dout valid after a read

    input       [6:0] rlen,                 // words to read, wtbt 11 (MAX_BURST > 1 only)
    output reg        dvalid = 1'b0         // dout has a new word (one clock)
);

localparam [16:0] STARTUP_CYCLES = MHZ * 150 + 1;      // 150 us
localparam integer CE_SPEC = (18 * MHZ + 999) / 1000;  // tCPH = 18 ns
localparam integer CEH = CE_HIGH != 0 ? CE_HIGH : CE_SPEC > 3 ? CE_SPEC : 3;
localparam integer CAP = 17 + CAPTURE;      // cnt at which read nibble 0 is taken

localparam CMD_RESET_ENABLE    = 8'h66;
localparam CMD_RESET           = 8'h99;
localparam CMD_ENTER_QUAD_MODE = 8'h35;
localparam CMD_QUAD_WRITE      = 8'h38;
localparam CMD_FAST_READ_QUAD  = 8'heb;

typedef enum bit [2:0] {
    ST_STARTUP,
    ST_QPI_RESET_ENABLE,
    ST_QPI_RESET,
    ST_RESET_ENABLE,
    ST_RESET,
    ST_ENTER_QUAD,
    ST_IDLE,
    ST_OP
} state_t;

// SIO and CE# built in the fabric (_p), then in the I/O cells one clock later
reg   [3:0] sio_o_p = 4'b0000;
reg   [3:0] sio_oe_p = 4'b0000;
reg         ce_p = 1'b1;
// PSRAM_CLK = ~clk, through the I/O cell like the data. With STOP_CLK it stays low while the
// chip isn't selected, to keep it from the analog video
altddio_out #(
    .width(1)
) clk_ddio (
    .datain_h(1'b0),
    .datain_l(STOP_CLK ? ~ce_p : 1'b1),
    .outclock(clk),
    .dataout(PSRAM_CLK),
    .aclr(1'b0),
    .aset(1'b0),
    .oe(1'b1),
    .oe_out(),
    .outclocken(1'b1),
    .sclr(1'b0),
    .sset(1'b0)
);

(* altera_attribute = "-name FAST_OUTPUT_REGISTER ON" *) reg [3:0] sio_o = 4'b0000;
(* altera_attribute = "-name FAST_OUTPUT_ENABLE_REGISTER ON", preserve *) reg [3:0] sio_oe = 4'b0000;
(* altera_attribute = "-name FAST_OUTPUT_REGISTER ON" *) reg ce_q = 1'b1;
always @(posedge clk) begin
    sio_o  <= sio_o_p;
    sio_oe <= sio_oe_p;
    ce_q   <= ce_p;
end
assign PSRAM_CE = ce_q;
assign PSRAM_SIO[0] = sio_oe[0] ? sio_o[0] : 1'bZ;
assign PSRAM_SIO[1] = sio_oe[1] ? sio_o[1] : 1'bZ;
assign PSRAM_SIO[2] = sio_oe[2] ? sio_o[2] : 1'bZ;
assign PSRAM_SIO[3] = sio_oe[3] ? sio_o[3] : 1'bZ;

// read capture in the I/O cell: rising edge (CAPTURE 0) or falling edge and
// then rising edge (CAPTURE 1); sio_c holds the nibble at the cnt == CAP + j
// edge
(* altera_attribute = "-name FAST_INPUT_REGISTER ON" *) reg [3:0] sio_i;
reg   [3:0] sio_c;
generate if (CAPTURE == 0) begin : cap_r
    always @(posedge clk) sio_i <= PSRAM_SIO;
    always @(*) sio_c = sio_i;
end else begin : cap_f
    always @(negedge clk) sio_i <= PSRAM_SIO;
    always @(posedge clk) sio_c <= sio_i;
end endgenerate

// requests: inputs registered, rising edges latched until served
reg         rd_s = 1'b0;
reg         rd_s2 = 1'b0;
reg         we_s = 1'b0;
reg         we_s2 = 1'b0;
reg  [22:0] addr_s;
reg  [16*WR_WORDS-1:0] din_s;
reg   [1:0] wtbt_s;
reg   [6:0] rlen_s;
reg         pend = 1'b0;
reg         pend_we;
reg   [6:0] pend_rlen;
reg  [22:0] pend_addr;
reg  [16*WR_WORDS-1:0] pend_din;
reg   [1:0] pend_wtbt;
wire        rd_edge = rd_s & ~rd_s2;
wire        we_edge = we_s & ~we_s2;
// request served now: the pending one, else a new edge (taken directly)
wire        q_v    = pend | rd_edge | we_edge;
wire        q_we   = pend ? pend_we : we_edge;
wire [22:0] q_addr = pend ? pend_addr : addr_s;
wire [16*WR_WORDS-1:0] q_din  = pend ? pend_din : din_s;
wire  [1:0] q_wtbt = pend ? pend_wtbt : wtbt_s;
wire  [6:0] q_rlen = pend ? pend_rlen : rlen_s;
reg         took_edge;              // the new edge went straight into ST_OP

state_t     state = ST_STARTUP;
reg  [16:0] wait_cnt = STARTUP_CYCLES;
localparam integer CW = MAX_BURST > 32 ? 9 : MAX_BURST > 1 ? 8 : 7;
reg  [CW-1:0] cnt;
reg   [7:0] cmd;
reg  [23:0] addr_sh;
reg  [16*WR_WORDS-1:0] wd;               // nibbles in the order they go out
reg  [15:0] rsh;
reg         we_l;
reg         word;                   // 4 nibbles (word), else 2 (byte)
reg   [8:0] burst_n;                // nibbles of a burst read
reg   [1:0] nib;                    // nibble of the word being read
reg         init_s = 1'b1;

// cycle cnt of an operation goes out on SIO/CE# at clk edge cnt (the edge
// after the one where cnt holds that value): 0,1 command, 2..7 address,
// write data 8.., or read wait 8..13 and read data 14..
wire [CW-1:0] n_word = word ? 4 : 2;
wire [CW-1:0] n_data = MAX_BURST > 1 && !we_l ? burst_n[CW-1:0] : n_word;
wire [CW-1:0] w_ceh = 8 + (word ? 4 * WR_WORDS : 2);                       // write: CE# high
wire [CW-1:0] r_ceh_c = 14 + n_data;                    // read: CE# high
wire [CW-1:0] r_end_c = CAP + n_data - 1;               // read: last nibble taken
wire [CW-1:0] w_done = w_ceh + CEH - 1;                 // back to ST_IDLE
wire [CW-1:0] r_done_c = r_ceh_c + CEH - 1 > r_end_c ? r_ceh_c + CEH - 1 : r_end_c;
// with bursts the sums are wider: registered (used from cnt 14 on)
reg  [CW-1:0] r_ceh_q, r_end_q, r_done_q;
always @(posedge clk) begin
    r_ceh_q  <= r_ceh_c;
    r_end_q  <= r_end_c;
    r_done_q <= r_done_c;
end
wire [CW-1:0] r_ceh = MAX_BURST > 1 ? r_ceh_q : r_ceh_c;
wire [CW-1:0] r_end = MAX_BURST > 1 ? r_end_q : r_end_c;
wire [CW-1:0] r_done = MAX_BURST > 1 ? r_done_q : r_done_c;

always @(posedge clk) begin
    rd_s   <= rd;
    rd_s2  <= rd_s;
    we_s   <= we;
    we_s2  <= we_s;
    addr_s <= addr;
    din_s  <= din;
    wtbt_s <= wtbt;
    rlen_s <= rlen;
    dvalid <= 1'b0;
    init_s <= init;
    took_edge = 1'b0;

    if (init_s) begin
        state    <= ST_STARTUP;
        wait_cnt <= STARTUP_CYCLES;
        ce_p     <= 1'b1;
        sio_oe_p <= 4'b0000;
        ready    <= 1'b0;
        pend     <= 1'b0;
    end else begin
        case (state)
        ST_STARTUP: begin
            ce_p     <= 1'b1;
            sio_oe_p <= 4'b0000;
            if (wait_cnt == 17'd0) begin
                state <= ST_QPI_RESET_ENABLE;
                cnt   <= 7'd0;
                cmd   <= CMD_RESET_ENABLE;
            end else
                wait_cnt <= wait_cnt - 1'd1;
        end

        // QPI format reset (if a previous core left the chip in QPI mode)
        ST_QPI_RESET_ENABLE, ST_QPI_RESET: begin
            cnt <= cnt + 1'd1;
            case (cnt)
            7'd0: begin ce_p <= 1'b0; sio_oe_p <= 4'b1111; sio_o_p <= cmd[7:4]; end
            7'd1: sio_o_p <= cmd[3:0];
            7'd2: begin ce_p <= 1'b1; sio_oe_p <= 4'b0000; end
            7'd15: begin
                cnt <= 7'd0;
                if (state == ST_QPI_RESET_ENABLE) begin
                    state <= ST_QPI_RESET;
                    cmd   <= CMD_RESET;
                end else begin
                    state <= ST_RESET_ENABLE;
                    cmd   <= CMD_RESET_ENABLE;
                end
            end
            default: ;
            endcase
        end

        // SPI format commands: 8 clocks, 1 bit per clock on SIO0
        ST_RESET_ENABLE, ST_RESET, ST_ENTER_QUAD: begin
            cnt <= cnt + 1'd1;
            if (cnt < 7'd8) begin
                ce_p     <= 1'b0;
                sio_oe_p <= 4'b0001;
                sio_o_p  <= {3'b000, cmd[7]};
                cmd      <= {cmd[6:0], 1'b0};
            end else if (cnt == 7'd8) begin
                ce_p     <= 1'b1;
                sio_oe_p <= 4'b0000;
            end else if (cnt == 7'd31) begin
                cnt <= 7'd0;
                case (state)
                ST_RESET_ENABLE: begin state <= ST_RESET;      cmd <= CMD_RESET;           end
                ST_RESET:        begin state <= ST_ENTER_QUAD; cmd <= CMD_ENTER_QUAD_MODE; end
                default: begin
                    state <= ST_IDLE;
                    ready <= 1'b1;
                end
                endcase
            end
        end

        ST_IDLE: begin
            sio_oe_p <= 4'b1111;
            sio_o_p  <= 4'b0000;
            if (q_v) begin
                pend      <= 1'b0;
                ready     <= 1'b0;
                took_edge = !pend;
                we_l     <= q_we;
                word     <= q_wtbt == 2'b11 || (!q_we && q_wtbt != 2'b00);
                burst_n  <= q_wtbt == 2'b00 ? 9'd2 : {q_rlen, 2'b00};
                nib      <= 2'd0;
                addr_sh  <= {1'b0, q_addr[22:1],
                             q_wtbt == 2'b00 ? q_addr[0] : q_wtbt == 2'b10};
                for (int i = 0; i < WR_WORDS; i++)
                    wd[16*(WR_WORDS-1-i) +: 16] <= {q_din[16*i +: 8], q_din[16*i+8 +: 8]};
                if (q_wtbt != 2'b11)
                    wd[16*WR_WORDS-1 -: 8] <= q_wtbt == 2'b10 ? q_din[15:8] : q_din[7:0];
                cmd      <= q_we ? CMD_QUAD_WRITE : CMD_FAST_READ_QUAD;
                ce_p     <= 1'b0;
                sio_o_p  <= q_we ? CMD_QUAD_WRITE[7:4] : CMD_FAST_READ_QUAD[7:4];
                cnt      <= 7'd1;
                state    <= ST_OP;
            end
        end

        ST_OP: begin
            cnt <= cnt + 1'd1;
            if (cnt == 7'd1)
                sio_o_p <= cmd[3:0];
            else if (cnt < 7'd8) begin
                sio_o_p <= addr_sh[23:20];
                addr_sh <= {addr_sh[19:0], 4'd0};
            end else if (we_l) begin
                if (cnt < w_ceh) begin
                    sio_o_p <= wd[16*WR_WORDS-1 -: 4];
                    wd      <= wd << 4;
                end else if (cnt == w_ceh) begin
                    ce_p  <= 1'b1;
                    ready <= !pend;
                end
                if (cnt == w_done) state <= ST_IDLE;
            end else begin
                // wait cycles 8..12 driven to 0000, released at 13
                if (cnt < 7'd13)
                    sio_o_p <= 4'b0000;
                else
                    sio_oe_p <= 4'b0000;
                if (cnt == r_ceh) ce_p <= 1'b1;
                if (cnt >= CAP && cnt <= r_end) begin
                    rsh <= {rsh[11:0], sio_c};
                    nib <= nib + 1'd1;
                    // a word of the burst before the last one
                    if (MAX_BURST > 1 && nib == 2'd3) begin
                        dout   <= {rsh[3:0], sio_c, rsh[11:4]};
                        dvalid <= 1'b1;
                    end
                end
                // last nibble: straight into dout
                if (cnt == r_end) begin
                    dout  <= word ? {rsh[3:0], sio_c, rsh[11:4]} : {rsh[3:0], sio_c, rsh[3:0], sio_c};
                    dvalid <= 1'b1;
                    ready <= !pend;
                end
                if (cnt == r_done) state <= ST_IDLE;
            end
        end

        default: state <= ST_STARTUP;
        endcase
    end

    // after the state machine: a new request not taken directly wins over a
    // pend or ready change at the same edge
    if ((rd_edge || we_edge) && !took_edge) begin
        pend      <= 1'b1;
        pend_we   <= we_edge;
        pend_addr <= addr_s;
        pend_din  <= din_s;
        pend_wtbt <= wtbt_s;
        pend_rlen <= rlen_s;
        ready     <= 1'b0;
    end
end

endmodule
