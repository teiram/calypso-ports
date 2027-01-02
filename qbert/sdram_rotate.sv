//============================================================================
//  QBert SDRAM: sprite ROM (bank 0) and rotated picture (banks 2 and 3, one
//  frame each, for scandoubler_rotate)
//
//  - Sprites: the board latches a new address every 1.6 us and loads the
//    shifters 400 ns (32 clocks) later, and again 800 ns after that. Both
//    halves (4 words) are read in one go when rom_load rises. They go first, so
//    the wait is one access of the picture at most: 3 + 15 + 8 clocks.
//  - Picture: bursts of 8 pixels, written across the picture and read along
//    the lines of the output. 16 x 16 pixels in a row of the SDRAM.
//  - clk: 80 MHz, the clock of the scandoubler (16 x the pixel clock).
//
//  From scandoubler_sdram.v of mist-modules, (c) 2013 Till Harbaum and
//  Alastair M. Robinson.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module sdram_rotate (
    input clk,
    input init,

    inout [15:0] SDRAM_DQ,
    output reg [11:0] SDRAM_A,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output reg [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,

    // download: a byte for each change of dl_req, from another clock
    input dl_req,
    input [14:0] dl_addr,           // words
    input [1:0] dl_ds,
    input [7:0] dl_data,

    // sprites, from another clock
    input rom_load,
    input [12:0] rom_addr,          // 64 bits
    output reg [63:0] rom_dout,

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

localparam [11:0] MODE = 12'b00_1_00_010_0_011;     // single writes, CL2, bursts of 8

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
reg [11:0] reset_cnt = 12'd2100;    // in cycles of 8 clocks, 210 us

// Requests from the other clocks
reg [2:0] load_s = 3'd0;
reg [2:0] dl_s = 3'd0;
reg rom_pend = 1'b0;
reg dl_done = 1'b0;
reg [7:0] col;

always @(posedge clk) begin
    sd_din <= SDRAM_DQ;
    dq_oe <= 1'b0;
    {SDRAM_DQMH, SDRAM_DQML} <= 2'b11;
    sd_cmd <= CMD_NOP;
    vidin_ack <= 1'b0;
    vidout_ack <= 1'b0;

    load_s <= {load_s[1:0], rom_load};
    dl_s <= {dl_s[1:0], dl_req};
    if (load_s[1] && !load_s[2]) rom_pend <= 1'b1;

    t <= t == t_last ? 4'd0 : t + 4'd1;

    if (init) begin
        reset_cnt <= 12'd2100;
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
            if (rom_pend) begin
                op <= OP_ROM;
                t_last <= 4'd9;
                rom_pend <= 1'b0;
                SDRAM_BA <= 2'b00;
                SDRAM_A <= {5'd0, rom_addr[12:6]};
                col <= {rom_addr[5:0], 2'b00};
            end else if (dl_s[2] != dl_done) begin
                op <= OP_DL;
                t_last <= 4'd7;
                dl_done <= dl_s[2];
                SDRAM_BA <= 2'b00;
                SDRAM_A <= {5'd0, dl_addr[14:8]};
                col <= dl_addr[7:0];
            end else if (vidin_req) begin
                op <= OP_VIDIN;
                t_last <= 4'd13;
                SDRAM_BA <= {1'b1, vidin_frame};
                SDRAM_A <= {vidin_col[9:4], vidin_row[9:4]};
            end else if (vidout_req) begin
                op <= OP_VIDOUT;
                t_last <= 4'd14;
                SDRAM_BA <= {1'b1, vidout_frame};
                SDRAM_A <= {vidout_row[9:4], vidout_col[9:4]};
                col <= {vidout_row[3:0], vidout_col[3], 3'b000};
            end else begin
                op <= OP_REFRESH;
                t_last <= 4'd7;
                sd_cmd <= CMD_AUTO_REFRESH;
            end
        end

        case (op)
            OP_ROM: begin
                if (t == T_CAS) begin
                    sd_cmd <= CMD_READ;
                    SDRAM_A <= {4'b0000, col};
                end
                if (t >= T_CAS && t < T_CAS + 4'd4) {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
                if (t == T_CAS + 4'd4) begin        // ends the burst after 4 words
                    sd_cmd <= CMD_PRECHARGE;
                    SDRAM_A[10] <= 1'b0;
                end
                if (t == T_READ) rom_dout[15:0] <= sd_din;
                if (t == T_READ + 4'd1) rom_dout[31:16] <= sd_din;
                if (t == T_READ + 4'd2) rom_dout[47:32] <= sd_din;
                if (t == T_READ + 4'd3) rom_dout[63:48] <= sd_din;
            end

            OP_DL: if (t == T_CAS) begin
                sd_cmd <= CMD_WRITE;
                SDRAM_A <= {4'b0100, col};          // auto precharge
                {SDRAM_DQMH, SDRAM_DQML} <= ~dl_ds;
                dq_out <= {dl_data, dl_data};
                dq_oe <= 1'b1;
            end

            OP_VIDIN: begin
                if (t >= T_CAS - 4'd1 && t < T_CAS + 4'd7) vidin_ack <= 1'b1;
                if (t >= T_CAS + 4'd1 && t < T_CAS + 4'd9) begin
                    sd_cmd <= CMD_WRITE;
                    SDRAM_A <= {1'b0, t == T_CAS + 4'd8, 2'b00, vidin_col[3:0], vidin_row[3:0]};
                    {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
                    dq_out <= vidin_d;
                    dq_oe <= 1'b1;
                end
            end

            OP_VIDOUT: begin
                if (t == T_CAS) begin
                    sd_cmd <= CMD_READ;
                    SDRAM_A <= {4'b0100, col};      // auto precharge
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
