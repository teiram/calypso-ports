//============================================================================
//  ESP-PSRAM64H (8MB, QSPI) controller for the Calypso powerpack add-on
//
//  Fixed timing, as psram64.sv of psram-test (Manuel Teira), run at
//  86.4 MHz (the chip, APS6404L family, allows 109 MHz at 3.3V at most):
//  - state machine on the rising edge of clk, SIO/CE# in the I/O cells
//  - PSRAM_CLK forwarded by an ALTDDIO_OUT clocked by a -90 degree copy of
//    clk (snes_calypso.sv)
//  - read data captured on the falling edge in the I/O cell, then on the
//    rising edge; first nibble taken at cnt 17
//  snes.sdc constrains the pins, so the timing analyzer checks it.
//
//  For the SNES port:
//  - Toggle based req/ack handshake towards snes_psram_bus.sv (clk_sys
//    falling edge, clk_sys = clk / 4, same PLL: every falling edge of
//    clk_sys is a rising edge of clk). Requests and results are registered
//    once more on the rising edge of clk: one full clk period in each
//    direction.
//  - On startup a QPI-mode RESET is sent before the SPI-mode RESET, so the
//    chip is reset even if a previous core left it in QPI mode.
//  - Write data is taken at cnt 7, not with the request (late DMA data).
//
//  Read: ~24 clk cycles (~280 ns at 86.4 MHz) from the bus request to the
//  clk_sys edge that sees the ack.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module psram_ctrl #(
    parameter MHZ = 87,          // clock frequency, used for the power-up delay
    parameter CE_HIGH = 3         // minimum CE# high cycles between operations
)(
    input             clk,        // controller clock (rising edge)
    input             rst_n,      // clk_sys domain

    inout       [3:0] PSRAM_SIO,
    output reg        PSRAM_CE = 1'b1,

    input             req,        // toggle: new operation requested
    input             we,         // 1 = write, 0 = read
    input      [22:0] addr,       // byte address
    input       [7:0] din,
    output reg  [7:0] dout,
    output reg        ack = 1'b0, // toggle: equals req when the operation is done
    output reg        ready = 1'b0 // initialization finished
);

localparam [15:0] STARTUP_CYCLES = MHZ * 160;   // >150 us after power-up

localparam CMD_RESET_ENABLE    = 8'h66;
localparam CMD_RESET           = 8'h99;
localparam CMD_ENTER_QUAD_MODE = 8'h35;
localparam CMD_QUAD_WRITE      = 8'h38;
localparam CMD_FAST_READ_QUAD  = 8'heb;

typedef enum bit [3:0] {
    ST_WAIT_LOCK,
    ST_STARTUP,
    ST_QPI_RESET_ENABLE,
    ST_QPI_RESET,
    ST_RESET_ENABLE,
    ST_RESET,
    ST_ENTER_QUAD,
    ST_IDLE,
    ST_OP,
    ST_GAP
} state_t;

// requests from the bus
reg         req_s = 1'b0;
reg         we_s;
reg  [22:0] addr_s;
reg   [7:0] din_s;
always @(posedge clk) begin
    req_s  <= req;
    we_s   <= we;
    addr_s <= addr;
    din_s  <= din;
end

// results to the bus
reg         ack_p = 1'b0, ready_p = 1'b0;
reg   [7:0] dout_p;
always @(posedge clk) begin
    ack   <= ack_p;
    dout  <= dout_p;
    ready <= ready_p;
end

reg   [1:0] rst_s = 2'b00;
always @(posedge clk) rst_s <= {rst_s[0], rst_n};

// SIO and CE# registers (I/O cells)
reg   [3:0] sio_o;
reg   [3:0] sio_oe = 4'b0000;
assign PSRAM_SIO[0] = sio_oe[0] ? sio_o[0] : 1'bZ;
assign PSRAM_SIO[1] = sio_oe[1] ? sio_o[1] : 1'bZ;
assign PSRAM_SIO[2] = sio_oe[2] ? sio_o[2] : 1'bZ;
assign PSRAM_SIO[3] = sio_oe[3] ? sio_o[3] : 1'bZ;

// read data: falling edge (I/O cell), then rising edge
reg   [3:0] sio_fall_n;
reg   [3:0] sio_fall;
always @(negedge clk) sio_fall_n <= PSRAM_SIO;
always @(posedge clk) sio_fall   <= sio_fall_n;

state_t     state = ST_WAIT_LOCK;
reg  [15:0] wait_cnt;
reg   [4:0] cnt;
reg   [7:0] cmd;
reg  [23:0] addr_sh;
reg   [7:0] din_l;
reg         we_l;
reg         req_l = 1'b0;

always @(posedge clk) begin
    if (!rst_s[1]) begin
        state    <= ST_WAIT_LOCK;
        PSRAM_CE <= 1'b1;
        sio_oe   <= 4'b0000;
        ready_p  <= 1'b0;
    end else begin
        case (state)

        ST_WAIT_LOCK: begin
            wait_cnt <= STARTUP_CYCLES;
            state    <= ST_STARTUP;
        end

        ST_STARTUP: begin
            PSRAM_CE <= 1'b1;
            sio_oe   <= 4'b0000;
            if (wait_cnt == 16'd0) begin
                state <= ST_QPI_RESET_ENABLE;
                cnt   <= 5'd0;
                cmd   <= CMD_RESET_ENABLE;
            end else
                wait_cnt <= wait_cnt - 1'd1;
        end

        // QPI format commands: 2 cycles, 4 bits per cycle
        ST_QPI_RESET_ENABLE, ST_QPI_RESET: begin
            cnt <= cnt + 1'd1;
            case (cnt)
            5'd0: begin PSRAM_CE <= 1'b0; sio_oe <= 4'b1111; sio_o <= cmd[7:4]; end
            5'd1: begin PSRAM_CE <= 1'b0; sio_oe <= 4'b1111; sio_o <= cmd[3:0]; end
            5'd2: begin PSRAM_CE <= 1'b1; sio_oe <= 4'b0000; end
            5'd7: begin
                cnt <= 5'd0;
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

        // SPI format commands: 8 cycles, 1 bit per cycle on SIO0
        ST_RESET_ENABLE, ST_RESET, ST_ENTER_QUAD: begin
            cnt <= cnt + 1'd1;
            if (cnt < 5'd8) begin
                PSRAM_CE <= 1'b0;
                sio_oe   <= 4'b0001;
                sio_o    <= {3'b000, cmd[7]};
                cmd      <= {cmd[6:0], 1'b0};
            end else if (cnt == 5'd8) begin
                PSRAM_CE <= 1'b1;
                sio_oe   <= 4'b0000;
            end else if (cnt == 5'd15) begin
                cnt <= 5'd0;
                case (state)
                ST_RESET_ENABLE: begin state <= ST_RESET;      cmd <= CMD_RESET;           end
                ST_RESET:        begin state <= ST_ENTER_QUAD; cmd <= CMD_ENTER_QUAD_MODE; end
                default:         begin state <= ST_IDLE;       ready_p <= 1'b1;            end
                endcase
            end
        end

        ST_IDLE: begin
            PSRAM_CE <= 1'b1;
            sio_oe   <= 4'b0000;
            if (req_s != req_l) begin
                req_l   <= req_s;
                we_l    <= we_s;
                addr_sh <= {1'b0, addr_s};
                cmd     <= we_s ? CMD_QUAD_WRITE : CMD_FAST_READ_QUAD;
                cnt     <= 5'd0;
                state   <= ST_OP;
            end
        end

        // cnt: 0,1 = command, 2..7 = address, then
        //   read:  8..16 = wait, 17,18 = data (from sio_fall), 19 = CE# high
        //   write: 8,9 = data, 10 = CE# high
        ST_OP: begin
            cnt <= cnt + 1'd1;
            if (cnt == 5'd7) din_l <= din_s;
            if (cnt == 5'd0) begin
                PSRAM_CE <= 1'b0; sio_oe <= 4'b1111; sio_o <= cmd[7:4];
            end else if (cnt == 5'd1) begin
                sio_o <= cmd[3:0];
            end else if (cnt < 5'd8) begin
                sio_o   <= addr_sh[23:20];
                addr_sh <= {addr_sh[19:0], 4'd0};
            end else if (we_l) begin
                if (cnt == 5'd8)
                    sio_o <= din_l[7:4];
                else if (cnt == 5'd9)
                    sio_o <= din_l[3:0];
                else begin
                    PSRAM_CE <= 1'b1;
                    sio_oe   <= 4'b0000;
                    ack_p    <= req_l;
                    cnt      <= 5'd0;
                    state    <= ST_GAP;
                end
            end else begin
                sio_oe <= 4'b0000;
                if (cnt == 5'd17)
                    dout_p[7:4] <= sio_fall;
                else if (cnt == 5'd18) begin
                    dout_p[3:0] <= sio_fall;
                    ack_p       <= req_l;
                end else if (cnt == 5'd19) begin
                    PSRAM_CE <= 1'b1;
                    cnt      <= 5'd0;
                    state    <= ST_GAP;
                end
            end
        end

        // keep CE# high before the next operation (tCPH)
        ST_GAP: begin
            PSRAM_CE <= 1'b1;
            sio_oe   <= 4'b0000;
            cnt <= cnt + 1'd1;
            if (cnt == CE_HIGH - 2) state <= ST_IDLE;
        end

        default: state <= ST_WAIT_LOCK;
        endcase
    end
end

endmodule
