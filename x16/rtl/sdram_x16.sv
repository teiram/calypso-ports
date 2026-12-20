// SDRAM controller for the X16: the video memory twice (banks 0 and 1) and the
// memory of the CPU (banks 2 and 3), with a fixed frame of 12 clocks at 100 MHz.
//
//   pos  CPU    slot A   slot B      CPU write   video write   refresh
//    0   ACT                         ACT         ACT (CPU)
//    1                   RD 3 *      RD 3 *      RD 3 *        REF
//    2   RD                                      RD (CPU)
//    3          ACT                              ACT bank 0
//    4                   RD 4 *      RD 4 *      RD 4 *
//    5          RD 1
//    6          RD 2
//    7          RD 3                 ACT slot B  ACT bank 1
//    8                   ACT         WR          WR bank 0     ACT slot B
//    9          RD 4                             WR bank 0
//   10                   RD 1        RD 1        WR bank 1     RD 1
//   11                   RD 2        RD 2        WR bank 1     RD 2
//                                                       * slot B of the frame before
//
// - Slots A and B read 64 bits for any of the readers of the video memory,
//   both banks have the same data. The half with the word asked for comes first.
// - Writes go 4 clocks after the last read, with the data bus free. A CPU write
//   takes slot A and a write to the video memory both slots.
// - A frame is a CPU cycle. The CPU skips one of each 25 to run at 8 MHz, and the
//   refresh goes in those.
// - CAS latency 2, single reads and writes. Commands and data leave from registers,
//   the data read is in dq_r three clocks after its command.

module sdram_x16 (
    inout [15:0] SDRAM_DQ,
    output reg [11:0] SDRAM_A,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output reg [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output reg SDRAM_CKE,

    input init,
    input clk,
    input [3:0] pos,            // position in the frame
    input idle_next,            // the CPU skips the next frame, stable from pos 2 to 11
    output ready,

    // Readers of the video memory, 32 bit words. req stays until gnt
    //   0, 1 tiles of the layers    2, 3 maps of the layers    4 sprites    5 CPU
    input [5:0] rd_req,
    input [89:0] rd_addr,
    output reg [5:0] rd_gnt,
    output reg [5:0] rd_dv,     // half a burst: the word asked for, then its pair
    output reg rd_second,
    output reg [31:0] rd_data,

    // Writes to the video memory, with a mask of bytes
    input vw_req,
    input [14:0] vw_addr,
    input [31:0] vw_data,
    input [3:0] vw_mask,
    output reg vw_gnt,

    // Memory of the CPU, taken at pos 0
    input m_req,
    input m_we,
    input [21:0] m_addr,
    input [7:0] m_din,
    output reg [7:0] m_dout     // after pos 6
);

    localparam [11:0] MODE = {2'b00, 1'b1, 2'b00, 3'd2, 1'b0, 3'b000};
    localparam [3:0] CMD_NOP = 4'b0111;
    localparam [3:0] CMD_ACTIVE = 4'b0011;
    localparam [3:0] CMD_READ = 4'b0101;
    localparam [3:0] CMD_WRITE = 4'b0100;
    localparam [3:0] CMD_PRECHARGE = 4'b0010;
    localparam [3:0] CMD_REFRESH = 4'b0001;
    localparam [3:0] CMD_MODE = 4'b0000;
    localparam [7:0] REFRESH_FRAMES = 8'd100;   // 131 allowed, a free frame each 25

    reg [3:0] cmd = CMD_NOP;
    assign {SDRAM_nCS, SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = cmd;

    (* preserve *) reg [15:0] dq_o;
    (* preserve *) reg [15:0] dq_oe = 16'd0;
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : dq
            assign SDRAM_DQ[i] = dq_oe[i] ? dq_o[i] : 1'bZ;
        end
    endgenerate

    /////////////////  Start  /////////////////

    reg [11:0] init_cnt = 12'd0;        // in frames of 120 ns
    reg running = 1'b0;
    assign ready = running;

    always @(posedge clk) begin
        if (init) begin
            init_cnt <= 12'd0;
            running <= 1'b0;
        end else if (pos == 4'd11 && !running) begin
            init_cnt <= init_cnt + 12'd1;
            running <= (init_cnt == 12'd2100);
        end
    end

    /////////////////  Choice of the readers  /////////////////

    // The CPU port, the tiles and the maps of both layers in turns, and the sprites
    reg layer_turn = 1'b0;
    reg [5:0] pick;

    always @(*) begin
        pick = 6'b000000;
        if (rd_req[5]) pick = 6'b100000;
        else if (rd_req[0] && !(layer_turn && rd_req[1])) pick = 6'b000001;
        else if (rd_req[1]) pick = 6'b000010;
        else if (rd_req[2]) pick = 6'b000100;
        else if (rd_req[3]) pick = 6'b001000;
        else if (rd_req[4]) pick = 6'b010000;
    end

    wire [14:0] pick_addr = ({15{pick[0]}} & rd_addr[14:0]) | ({15{pick[1]}} & rd_addr[29:15]) |
                            ({15{pick[2]}} & rd_addr[44:30]) | ({15{pick[3]}} & rd_addr[59:45]) |
                            ({15{pick[4]}} & rd_addr[74:60]) | ({15{pick[5]}} & rd_addr[89:75]);

    /////////////////  Frame  /////////////////

    // The position with a register for each one
    reg [11:0] at = 12'd0;
    integer k;
    always @(posedge clk)
        for (k = 0; k < 12; k = k + 1) at[k] <= (pos == ((k == 0) ? 4'd11 : k[3:0] - 4'd1));

    reg a_on = 1'b0;
    reg [5:0] a_who;
    reg [14:0] a_addr;
    reg b_on = 1'b0;
    reg [5:0] b_who;
    reg [14:0] b_addr;
    reg w_on = 1'b0;
    reg [14:0] w_addr;
    reg [31:0] w_data;
    reg [3:0] w_mask;
    reg m_rd = 1'b0;
    reg m_wr = 1'b0;
    reg m_bank;
    reg [8:0] m_col;
    reg [7:0] m_d;
    reg ref_next = 1'b0;                // refresh in the next frame
    reg ref_on = 1'b0;
    reg [7:0] ref_cnt = 8'd0;
    wire ref_due = idle_next && ref_cnt >= REFRESH_FRAMES;

    // Reads on their way: who and which part of the burst
    reg [5:0] t1_who, t2_who, t3_who, t4_who;
    reg [1:0] t1_n, t2_n, t3_n, t4_n;
    reg t1_m, t2_m, t3_m, t4_m;
    reg [15:0] dq_r;
    reg [15:0] low;

    always @(posedge clk) begin
        cmd <= CMD_NOP;
        {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
        dq_oe <= 16'd0;
        rd_gnt <= 6'd0;
        vw_gnt <= 1'b0;
        t1_who <= 6'd0;
        t1_m <= 1'b0;

        if (!running) begin
            a_on <= 1'b0;
            b_on <= 1'b0;
            w_on <= 1'b0;
            m_rd <= 1'b0;
            m_wr <= 1'b0;
            ref_on <= 1'b0;
            ref_next <= 1'b0;
            SDRAM_CKE <= (init_cnt >= 12'd1000);
            SDRAM_BA <= 2'd0;
            SDRAM_A <= MODE;
            if (at[0]) begin
                if (init_cnt == 12'd2000) begin
                    cmd <= CMD_PRECHARGE;
                    SDRAM_A <= 12'h400;
                end
                if (init_cnt >= 12'd2010 && init_cnt < 12'd2020) cmd <= CMD_REFRESH;
                if (init_cnt == 12'd2030) cmd <= CMD_MODE;
            end
        end else begin
            /////////////////  Decisions  /////////////////

            // The refresh is at pos 1, before it there is no slot B nor a video write
            if (at[2]) begin
                ref_next <= ref_due;
                a_on <= 1'b0;
                w_on <= 1'b0;
                if (!ref_on && !m_wr) begin
                    if (vw_req && !ref_due) begin
                        w_on <= 1'b1;
                        vw_gnt <= 1'b1;
                    end else if (pick != 6'd0) begin
                        a_on <= 1'b1;
                        rd_gnt <= pick;
                        if (pick[0] || pick[1]) layer_turn <= pick[0];
                    end
                end
                a_who <= pick;
                a_addr <= pick_addr;
                w_addr <= vw_addr;
                w_data <= vw_data;
                w_mask <= vw_mask;
            end


            if (at[6]) begin
                b_on <= 1'b0;
                if (!ref_next && !w_on && pick != 6'd0) begin
                    b_on <= 1'b1;
                    rd_gnt <= pick;
                    if (pick[0] || pick[1]) layer_turn <= pick[0];
                end
                b_who <= pick;
                b_addr <= pick_addr;
            end

            if (at[11]) begin
                ref_on <= ref_next;
                if (ref_next) ref_cnt <= 8'd0;
                else if (!(&ref_cnt)) ref_cnt <= ref_cnt + 8'd1;
            end

            /////////////////  CPU  /////////////////

            if (at[0]) begin
                m_rd <= m_req && !m_we;
                m_wr <= m_req && m_we;
                m_bank <= m_addr[21];
                m_col <= m_addr[8:0];
                m_d <= m_din;
                SDRAM_BA <= {1'b1, m_addr[21]};
                SDRAM_A <= m_addr[20:9];
                if (m_req) cmd <= CMD_ACTIVE;
            end
            if (at[2] && m_rd) begin
                cmd <= CMD_READ;
                SDRAM_BA <= {1'b1, m_bank};
                SDRAM_A <= {4'b0100, m_col[8:1]};
                t1_m <= 1'b1;
            end
            if (at[8] && m_wr) begin
                cmd <= CMD_WRITE;
                SDRAM_BA <= {1'b1, m_bank};
                SDRAM_A <= {4'b0100, m_col[8:1]};
                {SDRAM_DQMH, SDRAM_DQML} <= {~m_col[0], m_col[0]};
                dq_o <= {m_d, m_d};
                dq_oe <= 16'hffff;
            end

            /////////////////  Slot A  /////////////////

            if (a_on && at[3]) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= 2'd0;
                SDRAM_A <= {4'd0, a_addr[14:7]};
            end
            if (a_on && (at[5] || at[6] || at[7] || at[9])) begin
                cmd <= CMD_READ;
                SDRAM_BA <= 2'd0;
                SDRAM_A <= {1'b0, at[9], 2'b00, a_addr[6:1], a_addr[0] ^ (at[7] | at[9]), at[6] | at[9]};
                t1_who <= a_who;
                t1_n <= {at[7] | at[9], at[6] | at[9]};
            end

            /////////////////  Slot B  /////////////////

            if (b_on && (m_wr ? at[7] : at[8])) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= 2'd1;
                SDRAM_A <= {4'd0, b_addr[14:7]};
            end
            if (b_on && (at[10] || at[11] || at[1] || at[4])) begin
                cmd <= CMD_READ;
                SDRAM_BA <= 2'd1;
                SDRAM_A <= {1'b0, at[4], 2'b00, b_addr[6:1], b_addr[0] ^ (at[1] | at[4]), at[11] | at[4]};
                t1_who <= b_who;
                t1_n <= {at[1] | at[4], at[11] | at[4]};
            end

            /////////////////  Write to both banks  /////////////////

            if (w_on && (at[3] || at[7])) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= {1'b0, at[7]};
                SDRAM_A <= {4'd0, w_addr[14:7]};
            end
            if (w_on && (at[8] | at[9] | at[10] | at[11])) begin
                cmd <= CMD_WRITE;
                SDRAM_BA <= {1'b0, at[10] | at[11]};
                SDRAM_A <= {1'b0, at[9] | at[11], 2'b00, w_addr[6:0], at[9] | at[11]};
                {SDRAM_DQMH, SDRAM_DQML} <= (at[9] | at[11]) ? ~w_mask[3:2] : ~w_mask[1:0];
                dq_o <= (at[9] | at[11]) ? w_data[31:16] : w_data[15:0];
                dq_oe <= 16'hffff;
            end

            if (ref_on && at[1]) cmd <= CMD_REFRESH;
        end
    end

    /////////////////  Data read  /////////////////

    always @(posedge clk) begin
        dq_r <= SDRAM_DQ;
        {t2_who, t3_who, t4_who} <= {t1_who, t2_who, t3_who};
        {t2_n, t3_n, t4_n} <= {t1_n, t2_n, t3_n};
        {t2_m, t3_m, t4_m} <= {t1_m, t2_m, t3_m};
        if (t4_who != 6'd0 && !t4_n[0]) low <= dq_r;
        if (t4_m) m_dout <= m_col[0] ? dq_r[15:8] : dq_r[7:0];
        rd_dv <= t4_n[0] ? t4_who : 6'd0;
        rd_second <= t4_n[1];
        rd_data <= {dq_r, low};
    end

endmodule
