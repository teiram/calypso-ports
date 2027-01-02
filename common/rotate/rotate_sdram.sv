//============================================================================
//  SDRAM with the ROMs of a core (bank 0) and its rotated picture (banks 2 and
//  3, one frame each, for scandoubler_rotate)
//
//  - ROMs: PORTS readers of 16 bits. Each one is read again when its address
//    changes. They go before the picture, the lowest port first. The worst wait
//    is a refresh or an access of the picture (15 clocks), then 10 clocks for
//    each port, this one and those before it, and 2 more.
//  - Picture: bursts of 8 pixels, written across the picture and read along
//    the lines of the output. 16 x 16 pixels in a row of the SDRAM.
//  - clk: the clock of the scandoubler, 16 x the pixel clock, up to 100 MHz.
//    The addresses come from clocks of the same PLL.
//
//  From scandoubler_sdram.v of mist-modules, (c) 2013 Till Harbaum and
//  Alastair M. Robinson.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module rotate_sdram #(
    parameter PORTS = 1,
    parameter REFRESH = 1400        // clocks between refreshes, 15.6 us at most
) (
    input clk,
    input init,

    inout [15:0] SDRAM_DQ,
    output reg [12:0] SDRAM_A,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output reg [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,

    // download: a byte for each change of dl_req
    input dl_active,
    input dl_req,
    input [20:0] dl_addr,           // bytes
    input [7:0] dl_data,

    input [PORTS*20-1:0] rom_addr,  // words, port 0 in the lowest bits
    output reg [PORTS*16-1:0] rom_dout,

    // picture
    input vidin_req,
    input vidin_frame,
    input [9:0] vidin_row,
    input [9:0] vidin_col,
    input [15:0] vidin_d,
    output reg vidin_ack,

    input vidout_req,
    input vidout_frame,
    input [9:0] vidout_row,
    input [9:0] vidout_col,
    output reg [15:0] vidout_d,
    output reg vidout_ack
);

localparam [12:0] MODE = 13'b000_1_00_010_0_011;    // single writes, CL2, bursts of 8

localparam CMD_NOP = 4'b0111;
localparam CMD_ACTIVE = 4'b0011;
localparam CMD_READ = 4'b0101;
localparam CMD_WRITE = 4'b0100;
localparam CMD_PRECHARGE = 4'b0010;
localparam CMD_AUTO_REFRESH = 4'b0001;
localparam CMD_LOAD_MODE = 4'b0000;

// command at t = 0 (row), 2 (column); the first word read is in sd_din at t = 6
localparam [3:0] T_CAS = 4'd2;
localparam [3:0] T_READ = 4'd6;

localparam [2:0] OP_REFRESH = 3'd0;
localparam [2:0] OP_ROM = 3'd1;
localparam [2:0] OP_DL = 3'd2;
localparam [2:0] OP_VIDIN = 3'd3;
localparam [2:0] OP_VIDOUT = 3'd4;

reg [3:0] sd_cmd = CMD_NOP;
assign SDRAM_nCS = sd_cmd[3];
assign SDRAM_nRAS = sd_cmd[2];
assign SDRAM_nCAS = sd_cmd[1];
assign SDRAM_nWE = sd_cmd[0];

reg [15:0] sd_din;
reg [15:0] dq_out;
reg dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'bZZZZZZZZZZZZZZZZ;

reg [3:0] t = 4'd0;
reg [3:0] t_last = 4'd7;
reg [2:0] op = OP_REFRESH;
reg [11:0] reset_cnt = 12'd2600;    // in cycles of 8 clocks, 208 us at 100 MHz
reg [10:0] refresh_cnt = 11'd0;
reg [7:0] col;

reg [2:0] dl_s = 3'd0;
reg dl_done = 1'b0;

// Addresses registered here, and the ones already read
reg [PORTS*20-1:0] addr_r;
reg [PORTS*20-1:0] addr_last;
reg [PORTS-1:0] valid = {PORTS{1'b0}};
reg [PORTS-1:0] pend = {PORTS{1'b0}};

integer i;
integer sel;
integer port = 0;
reg any;

// The lowest port waiting
always @(*) begin
    sel = 0;
    any = 1'b0;
    for (i = PORTS - 1; i >= 0; i = i - 1) begin
        if (pend[i]) begin
            sel = i;
            any = 1'b1;
        end
    end
end

always @(posedge clk) begin
    sd_din <= SDRAM_DQ;
    dq_oe <= 1'b0;
    {SDRAM_DQMH, SDRAM_DQML} <= 2'b11;
    sd_cmd <= CMD_NOP;
    vidin_ack <= 1'b0;
    vidout_ack <= 1'b0;

    dl_s <= {dl_s[1:0], dl_req};
    addr_r <= rom_addr;
    for (i = 0; i < PORTS; i = i + 1)
        pend[i] <= !dl_active && (!valid[i] || addr_r[i*20 +: 20] != addr_last[i*20 +: 20]);

    t <= t == t_last ? 4'd0 : t + 4'd1;
    if (refresh_cnt != REFRESH) refresh_cnt <= refresh_cnt + 11'd1;
    if (dl_active) valid <= {PORTS{1'b0}};

    if (init) begin
        reset_cnt <= 12'd2600;
        t <= 4'd0;
        t_last <= 4'd7;
        op <= OP_REFRESH;
        dl_done <= dl_s[2];
    end else if (reset_cnt != 12'd0) begin
        if (t == t_last) reset_cnt <= reset_cnt - 12'd1;
        dl_done <= dl_s[2];
        if (t == 4'd0) begin
            SDRAM_BA <= 2'b00;
            if (reset_cnt == 12'd12) begin
                sd_cmd <= CMD_PRECHARGE;
                SDRAM_A[10] <= 1'b1;
            end
            if (reset_cnt <= 12'd10 && reset_cnt > 12'd2) sd_cmd <= CMD_AUTO_REFRESH;
            if (reset_cnt == 12'd1) begin
                sd_cmd <= CMD_LOAD_MODE;
                SDRAM_A <= MODE;
            end
        end
    end else begin
        if (t == 4'd0) begin
            sd_cmd <= CMD_ACTIVE;
            if (refresh_cnt == REFRESH) begin
                op <= OP_REFRESH;
                t_last <= 4'd7;
                sd_cmd <= CMD_AUTO_REFRESH;
                refresh_cnt <= 11'd0;
            end else if (any) begin
                op <= OP_ROM;
                t_last <= 4'd7;
                port <= sel;
                addr_last[sel*20 +: 20] <= addr_r[sel*20 +: 20];
                valid[sel] <= 1'b1;
                pend[sel] <= 1'b0;
                SDRAM_BA <= 2'b00;
                SDRAM_A <= {1'b0, addr_r[sel*20 + 8 +: 12]};
                col <= addr_r[sel*20 +: 8];
            end else if (dl_s[2] != dl_done) begin
                op <= OP_DL;
                t_last <= 4'd7;
                dl_done <= dl_s[2];
                SDRAM_BA <= 2'b00;
                SDRAM_A <= {1'b0, dl_addr[20:9]};
                col <= dl_addr[8:1];
            end else if (vidin_req) begin
                op <= OP_VIDIN;
                t_last <= 4'd13;
                SDRAM_BA <= {1'b1, vidin_frame};
                SDRAM_A <= {1'b0, vidin_col[9:4], vidin_row[9:4]};
            end else if (vidout_req) begin
                op <= OP_VIDOUT;
                t_last <= 4'd14;
                SDRAM_BA <= {1'b1, vidout_frame};
                SDRAM_A <= {1'b0, vidout_row[9:4], vidout_col[9:4]};
                col <= {vidout_row[3:0], vidout_col[3], 3'b000};
            end else begin
                op <= OP_REFRESH;
                t_last <= 4'd7;
                sd_cmd <= CMD_AUTO_REFRESH;
                refresh_cnt <= 11'd0;
            end
        end

        case (op)
            OP_ROM: begin
                if (t == T_CAS) begin
                    sd_cmd <= CMD_READ;
                    SDRAM_A <= {5'b00000, col};
                    {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
                end
                if (t == T_CAS + 4'd1) {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
                if (t == T_CAS + 4'd3) begin        // ends the burst
                    sd_cmd <= CMD_PRECHARGE;
                    SDRAM_A[10] <= 1'b0;
                end
                if (t == T_READ) rom_dout[port*16 +: 16] <= sd_din;
            end

            OP_DL: if (t == T_CAS) begin
                sd_cmd <= CMD_WRITE;
                SDRAM_A <= {5'b00100, col};         // auto precharge
                {SDRAM_DQMH, SDRAM_DQML} <= {~dl_addr[0], dl_addr[0]};
                dq_out <= {dl_data, dl_data};
                dq_oe <= 1'b1;
            end

            OP_VIDIN: begin
                if (t >= T_CAS - 4'd1 && t < T_CAS + 4'd7) vidin_ack <= 1'b1;
                if (t >= T_CAS + 4'd1 && t < T_CAS + 4'd9) begin
                    sd_cmd <= CMD_WRITE;
                    SDRAM_A <= {2'b00, t == T_CAS + 4'd8, 2'b00, vidin_col[3:0], vidin_row[3:0]};
                    {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
                    dq_out <= vidin_d;
                    dq_oe <= 1'b1;
                end
            end

            OP_VIDOUT: begin
                if (t == T_CAS) begin
                    sd_cmd <= CMD_READ;
                    SDRAM_A <= {5'b00100, col};     // auto precharge
                end
                if (t >= T_CAS) {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
                if (t >= T_READ && t < T_READ + 4'd8) begin
                    vidout_d <= sd_din;
                    vidout_ack <= 1'b1;
                end
            end

            default: ;
        endcase
    end
end

endmodule
