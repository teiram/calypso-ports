//============================================================================
//  QPI PSRAM controller with run time timing settings, for testing
//  (ESP-PSRAM64H / APS6404L, 8MB)
//
//  - State machine on the rising edge of clk, SIO/CE# in the I/O cells.
//  - PSRAM_CLK is clk inverted (ALTDDIO_OUT in the top): the chip samples
//    SIO half a period after the FPGA drives it, at any frequency.
//  - Read data is captured by clk_cap, a copy of clk moved by the PLL phase
//    steps (phase phi), and taken into clk through the edge that is at
//    least a quarter period away from it (`csel`). Sample n of nibble j is
//    taken `lat` clocks later: the capture point is lat * T + phi.
//  - Write data comes from the host one word ahead (wnext), read words go out
//    on rvalid. Bursts of 1, 4 or 16 words (never across a 1KB page).
//  - CE# stays high exactly `gap` clocks between operations; the read data
//    still in the capture pipeline does not hold the next operation.
//  - SIO is driven whenever the chip does not drive it (see ST_IDLE). In the
//    read wait cycles it is driven to 0000 (pdrv 1) and released one cycle
//    before the first data nibble: the chip reads SIO there, and a floating
//    bus gives data dependent read errors (powerpack, 86-117 MHz); 1111
//    makes every read fail.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//============================================================================

module psram_qpi (
    input             clk,
    input             clk_cap,
    input             rst,            // synchronous to clk

    inout       [3:0] PSRAM_SIO,
    output reg        PSRAM_CE = 1'b1,

    // settings (static while busy)
    input       [5:0] gap,            // CE# high clocks between operations (>= 1)
    input       [1:0] lat,            // capture delay, whole clocks
    input       [1:0] csel,           // handoff edge for phi, see the capture
    input       [4:0] bl,             // burst length in words: 1, 4 or 16
    input       [1:0] pdrv,           // SIO in the read wait cycles: 0 float, 1 drive 0, 2 drive 1

    // operations
    output            ready,          // initialized and able to take req now
    input             req,
    input             we,
    input      [21:0] waddr,          // word address
    output reg        take = 1'b0,    // req taken (waddr/we may change next clock)
    input      [15:0] wdata,          // next word to write
    output reg        wnext = 1'b0,   // wdata used: present the next one
    output reg [15:0] rdata,
    output reg        rvalid = 1'b0,
    output            idle            // no operation or read data in flight
);

localparam [15:0] STARTUP_CYCLES = 16'd32767;  // >150 us up to 218 MHz

localparam CMD_RESET_ENABLE    = 8'h66;
localparam CMD_RESET           = 8'h99;
localparam CMD_ENTER_QUAD_MODE = 8'h35;
localparam CMD_QUAD_WRITE      = 8'h38;
localparam CMD_FAST_READ_QUAD  = 8'heb;

typedef enum bit [3:0] {
    ST_STARTUP,
    ST_QPI_RESET_ENABLE,
    ST_QPI_RESET,
    ST_RESET_ENABLE,
    ST_RESET,
    ST_ENTER_QUAD,
    ST_IDLE,
    ST_OP
} state_t;

// SIO and CE# registers: built in the fabric (_p), then copied into the
// I/O cells one clock later, so the state machine has a whole clock
reg   [3:0] sio_o_p;
reg   [3:0] sio_oe_p = 4'b0000;
reg         ce_p = 1'b1;
reg   [3:0] sio_o;
(* preserve *) reg [3:0] sio_oe = 4'b0000;   // one per I/O cell
always @(posedge clk) begin
    PSRAM_CE <= ce_p;
    sio_o    <= sio_o_p;
    sio_oe   <= sio_oe_p;
end
assign PSRAM_SIO[0] = sio_oe[0] ? sio_o[0] : 1'bZ;
assign PSRAM_SIO[1] = sio_oe[1] ? sio_o[1] : 1'bZ;
assign PSRAM_SIO[2] = sio_oe[2] ? sio_o[2] : 1'bZ;
assign PSRAM_SIO[3] = sio_oe[3] ? sio_o[3] : 1'bZ;

// read capture: clk_cap (I/O cell), then into clk through the edge that is
// at least T/4 away from the clk_cap edge (phi = clk_cap phase):
//   csel 0, phi in [T/4, 3T/4): rising edge
//   csel 1, phi in [3T/4, T):   falling edge
//   csel 2, phi in [0, T/4):    falling edge, then one more rising edge
// in all cases cap_q at rising edge n holds the sample of clk_cap edge n-2
reg   [3:0] cap_r;
reg   [3:0] cap_p, cap_n, cap_n1, cap_q;
always @(posedge clk_cap) cap_r <= PSRAM_SIO;
always @(posedge clk)     cap_p <= cap_r;
always @(negedge clk)     cap_n <= cap_r;
always @(posedge clk)     cap_n1 <= cap_n;
always @(posedge clk)     cap_q <= csel == 2'd0 ? cap_p : csel == 2'd1 ? cap_n : cap_n1;

state_t     state = ST_STARTUP;
reg  [15:0] wait_cnt = 16'd0;
reg   [6:0] cnt;
reg   [7:0] cmd;
reg  [23:0] addr_sh;
reg  [15:0] wd;
reg         we_l;
reg   [6:0] last;                 // last data cycle of the operation
reg   [5:0] gcnt = 6'd0;          // CE# high clocks still to go
reg         gap_ok = 1'b1;        // gcnt == 0: CE# may go low at this edge
// phase of the operation at the next cycle (registered compares of cnt)
reg         f_c1;                 // second command nibble
reg         f_addr;               // address nibbles
reg         f_data;               // data nibbles (write) or wait/data (read)
reg         f_load;               // load the next write word
reg         f_rd = 1'b0;          // a read data nibble leaves the chip

assign ready = state == ST_IDLE && gap_ok;

// nibble j of a read leaves the chip at cycle 14 + j (plus the I/O cell
// stage); tok marks those cycles and is delayed 2 + lat clocks to cap_q
reg   [6:0] tok = 7'd0;
reg   [1:0] nib = 2'd0;
reg  [11:0] racc;
wire        rd_now = f_rd;
assign idle = state == ST_IDLE && tok == 7'd0 && !rd_now;

always @(posedge clk) begin
    rvalid <= 1'b0;
    if (rst) begin
        tok <= 7'd0;
        nib <= 2'd0;
    end else begin
        tok <= {tok[5:0], rd_now};
        if (tok[2 + lat]) begin
            nib <= nib + 1'd1;
            if (nib == 2'd3) begin
                rdata  <= {racc, cap_q};
                rvalid <= 1'b1;
            end else
                racc <= {racc[7:0], cap_q};
        end
    end
end

always @(posedge clk) begin
    take  <= 1'b0;
    wnext <= 1'b0;
    if (rst) begin
        state    <= ST_STARTUP;
        wait_cnt <= STARTUP_CYCLES;
        ce_p <= 1'b1;
        sio_oe_p <= 4'b0000;
        gcnt     <= 6'd0;
        gap_ok   <= 1'b1;
        f_rd     <= 1'b0;
    end else begin
        if (gcnt != 6'd0) begin
            gcnt   <= gcnt - 1'd1;
            gap_ok <= gcnt == 6'd1;
        end

        case (state)
        ST_STARTUP: begin
            ce_p <= 1'b1;
            sio_oe_p <= 4'b0000;
            if (wait_cnt == 16'd0) begin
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
                ce_p <= 1'b0;
                sio_oe_p <= 4'b0001;
                sio_o_p <= {3'b000, cmd[7]};
                cmd      <= {cmd[6:0], 1'b0};
            end else if (cnt == 7'd8) begin
                ce_p <= 1'b1;
                sio_oe_p <= 4'b0000;
            end else if (cnt == 7'd31) begin
                cnt <= 7'd0;
                case (state)
                ST_RESET_ENABLE: begin state <= ST_RESET;      cmd <= CMD_RESET;           end
                ST_RESET:        begin state <= ST_ENTER_QUAD; cmd <= CMD_ENTER_QUAD_MODE; end
                default:         state <= ST_IDLE;
                endcase
            end
        end

        // SIO driven while idle: after a read the drivers come back one
        // clock after CE# goes high, so they are on before the next command
        ST_IDLE: begin
            sio_oe_p <= 4'b1111;
            if (req && gap_ok) begin
                take     <= 1'b1;
                we_l     <= we;
                addr_sh  <= {1'b0, waddr, 1'b0};
                cmd      <= we ? CMD_QUAD_WRITE : CMD_FAST_READ_QUAD;
                last     <= we ? 7'd7 + {bl, 2'b00} : 7'd13 + {bl, 2'b00};
                ce_p <= 1'b0;
                sio_oe_p <= 4'b1111;
                sio_o_p <= we ? CMD_QUAD_WRITE[7:4] : CMD_FAST_READ_QUAD[7:4];
                cnt      <= 7'd1;
                f_c1     <= 1'b1;
                f_addr   <= 1'b0;
                f_data   <= 1'b0;
                f_load   <= 1'b0;
                gap_ok   <= 1'b0;
                state    <= ST_OP;
            end
        end

        // cnt (cycle of the operation, CE# low at 0): 0,1 command, 2..7
        // address, then write data 8.., or 8..13 wait and read data 14..
        ST_OP: begin
            cnt    <= cnt + 1'd1;
            f_c1   <= 1'b0;
            f_addr <= cnt >= 7'd1 && cnt < 7'd7;
            f_data <= cnt >= 7'd7 && cnt < last;
            f_load <= we_l && cnt[1:0] == 2'b10 && cnt >= 7'd6 && cnt + 7'd1 < last;
            f_rd   <= !we_l && cnt >= 7'd14 && cnt <= last;   // one clock later: I/O cell stage
            if (f_addr) begin
                sio_o_p <= addr_sh[23:20];
                addr_sh <= {addr_sh[19:0], 4'd0};
            end else if (f_data) begin
                if (we_l) begin
                    sio_o_p <= wd[15:12];
                    wd    <= {wd[11:0], 4'd0};
                end else if (pdrv != 2'd0 && cnt < 7'd13) begin
                    // wait cycles 8..12 driven, released one cycle before
                    // the chip drives the first nibble (cycle 14)
                    sio_oe_p <= 4'b1111;
                    sio_o_p  <= pdrv == 2'd2 ? 4'b1111 : 4'b0000;
                end else
                    sio_oe_p <= 4'b0000;
            end else if (f_c1) begin
                sio_o_p <= cmd[3:0];
            end else begin
                ce_p <= 1'b1;
                gcnt     <= gap - 1'd1;
                gap_ok   <= gap == 6'd1;
                state    <= ST_IDLE;
            end
            // next write word: loaded on the cycle before its first nibble
            if (f_load) begin
                wd    <= wdata;
                wnext <= 1'b1;
            end
        end

        default: state <= ST_STARTUP;
        endcase
    end
end

endmodule
