// SDRAM controller for the CYC1000's 8 MB SDRAM (4 banks x 4096 rows x 256 columns x 16 bit),
// CAS latency 2, burst length 8. Two clients that never overlap: single word writes (game
// download) and streaming reads of whole bursts (one picture line), page mode within a row.
// Word address: column [7:0], row [19:8], bank [21:20].

module gnw_sdram #(
    parameter CLK_HZ = 85_200_000,
    parameter RD_LAT = 3 // clocks from the READ command register to the DQ capture register
) (
    input clk,
    input init,

    inout [15:0] SDRAM_DQ,
    output reg [11:0] SDRAM_A,
    output reg [1:0] SDRAM_BA,
    output SDRAM_DQML,
    output SDRAM_DQMH,
    output SDRAM_nCS,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_nWE,
    output SDRAM_CKE,

    output ready,

    input wr_req,
    input [21:0] wr_addr,
    input [15:0] wr_data,

    // rd_addr and rd_len are multiples of 8 words
    input rd_req,
    input [21:0] rd_addr,
    input [10:0] rd_len,
    output rd_valid,
    output reg [15:0] rd_data
);

    localparam INIT_CLKS = (CLK_HZ/32000)*8;  // 250 us, a multiple of 8
    localparam RFSH_CLKS = CLK_HZ/64102 - 1;  // 64 ms / 4096 rows
    localparam MODE = 12'b00_1_00_010_0_011;  // single writes, CL2, sequential, BL8

    localparam CMD_NOP = 4'b0111;
    localparam CMD_ACTIVE = 4'b0011;
    localparam CMD_READ = 4'b0101;
    localparam CMD_WRITE = 4'b0100;
    localparam CMD_PRECHARGE = 4'b0010;
    localparam CMD_REFRESH = 4'b0001;
    localparam CMD_LOAD_MODE = 4'b0000;

    localparam ST_INIT = 3'd0;
    localparam ST_IDLE = 3'd1;
    localparam ST_WAIT = 3'd2;
    localparam ST_WRITE = 3'd3;
    localparam ST_READ = 3'd4;
    localparam ST_PRECHARGE = 3'd5;
    localparam ST_ACTIVE = 3'd6;

    reg [15:0] dq_out;
    reg dq_oe = 1'b0;
    assign SDRAM_DQ = dq_oe ? dq_out : 16'hzzzz;

    reg [3:0] cmd = CMD_NOP;
    assign SDRAM_nCS = cmd[3];
    assign SDRAM_nRAS = cmd[2];
    assign SDRAM_nCAS = cmd[1];
    assign SDRAM_nWE = cmd[0];
    assign SDRAM_CKE = 1'b1;
    assign SDRAM_DQML = 1'b0;
    assign SDRAM_DQMH = 1'b0;

    reg [2:0] state = ST_INIT;
    reg [2:0] next_state;
    reg [3:0] wait_cnt;
    reg [15:0] init_cnt = 16'd0;
    reg init_done = 1'b0;
    assign ready = init_done;

    reg [11:0] rfsh_cnt = 12'd0;
    reg [3:0] rfsh_pend = 4'd0;
    wire rfsh_tick = rfsh_cnt == RFSH_CLKS;
    reg rfsh_take;

    reg wr_pend = 1'b0;
    reg [21:0] wr_addr_l;
    reg [15:0] wr_data_l;

    reg rd_pend = 1'b0;
    reg [21:0] rd_ptr;
    reg [10:0] rd_left;
    reg [2:0] burst_cnt;

    reg [RD_LAT-1:0] rd_sr = 0;
    reg [3:0] valid_cnt = 4'd0;
    assign rd_valid = valid_cnt != 4'd0;

    wire [15:0] init_rel = init_cnt - INIT_CLKS[15:0];

    always @(posedge clk) begin
        cmd <= CMD_NOP;
        dq_oe <= 1'b0;
        rfsh_take = 1'b0;

        // read data path: 8 valid words per READ, RD_LAT clocks after it
        rd_sr <= {rd_sr[RD_LAT-2:0], 1'b0};
        rd_data <= SDRAM_DQ;
        if (rd_sr[RD_LAT-1]) begin
            valid_cnt <= 4'd8;
        end else if (valid_cnt != 4'd0) begin
            valid_cnt <= valid_cnt - 4'd1;
        end

        if (wr_req) begin
            wr_pend <= 1'b1;
            wr_addr_l <= wr_addr;
            wr_data_l <= wr_data;
        end
        if (rd_req) begin
            rd_pend <= 1'b1;
            rd_ptr <= rd_addr;
            rd_left <= rd_len;
        end

        rfsh_cnt <= rfsh_tick ? 12'd0 : rfsh_cnt + 12'd1;

        case (state)
            ST_INIT: begin
                init_cnt <= init_cnt + 16'd1;
                if (init_rel == 16'd0) begin
                    cmd <= CMD_PRECHARGE;
                    SDRAM_A[10] <= 1'b1;
                end
                if (init_rel >= 16'd8 && init_rel <= 16'd64 && init_rel[2:0] == 3'd0) begin
                    cmd <= CMD_REFRESH;
                end
                if (init_rel == 16'd80) begin
                    cmd <= CMD_LOAD_MODE;
                    SDRAM_A <= MODE;
                    SDRAM_BA <= 2'b00;
                end
                if (init_rel == 16'd88) begin
                    init_done <= 1'b1;
                    state <= ST_IDLE;
                end
            end

            ST_IDLE: begin
                if (rfsh_pend != 4'd0) begin
                    cmd <= CMD_REFRESH;
                    rfsh_take = 1'b1;
                    wait_cnt <= 4'd6;
                    next_state <= ST_IDLE;
                    state <= ST_WAIT;
                end else if (wr_pend) begin
                    cmd <= CMD_ACTIVE;
                    SDRAM_A <= wr_addr_l[19:8];
                    SDRAM_BA <= wr_addr_l[21:20];
                    wait_cnt <= 4'd0;
                    next_state <= ST_WRITE;
                    state <= ST_WAIT;
                end else if (rd_pend) begin
                    rd_pend <= 1'b0;
                    state <= ST_ACTIVE;
                end
            end

            ST_WAIT: begin
                if (wait_cnt == 4'd0) begin
                    state <= next_state;
                end else begin
                    wait_cnt <= wait_cnt - 4'd1;
                end
            end

            ST_WRITE: begin
                wr_pend <= 1'b0;
                cmd <= CMD_WRITE;
                SDRAM_A <= {4'b0100, wr_addr_l[7:0]}; // auto precharge
                SDRAM_BA <= wr_addr_l[21:20];
                dq_out <= wr_data_l;
                dq_oe <= 1'b1;
                wait_cnt <= 4'd4;
                next_state <= ST_IDLE;
                state <= ST_WAIT;
            end

            ST_ACTIVE: begin
                cmd <= CMD_ACTIVE;
                SDRAM_A <= rd_ptr[19:8];
                SDRAM_BA <= rd_ptr[21:20];
                burst_cnt <= 3'd0;
                wait_cnt <= 4'd0;
                next_state <= ST_READ;
                state <= ST_WAIT;
            end

            // a READ every 8 clocks keeps the data bus busy; precharge BL clocks after
            // the last READ of a row or of the transfer
            ST_READ: begin
                burst_cnt <= burst_cnt + 3'd1;
                if (burst_cnt == 3'd0) begin
                    cmd <= CMD_READ;
                    SDRAM_A <= {4'b0000, rd_ptr[7:0]};
                    SDRAM_BA <= rd_ptr[21:20];
                    rd_sr[0] <= 1'b1;
                    rd_ptr <= rd_ptr + 22'd8;
                    rd_left <= rd_left - 11'd8;
                end
                if (burst_cnt == 3'd7 && (rd_left == 11'd0 || rd_ptr[7:0] == 8'd0)) begin
                    state <= ST_PRECHARGE;
                end
            end

            ST_PRECHARGE: begin
                cmd <= CMD_PRECHARGE;
                SDRAM_A[10] <= 1'b1;
                wait_cnt <= 4'd0;
                next_state <= (rd_left == 11'd0) ? ST_IDLE : ST_ACTIVE;
                state <= ST_WAIT;
            end

            default: state <= ST_IDLE;
        endcase

        if (!init_done) begin
            rfsh_pend <= 4'd0;
        end else if (rfsh_tick & ~rfsh_take) begin
            rfsh_pend <= rfsh_pend + 4'd1;
        end else if (~rfsh_tick & rfsh_take) begin
            rfsh_pend <= rfsh_pend - 4'd1;
        end

        if (init) begin
            state <= ST_INIT;
            init_cnt <= 16'd0;
            init_done <= 1'b0;
            wr_pend <= 1'b0;
            rd_pend <= 1'b0;
        end
    end

endmodule
