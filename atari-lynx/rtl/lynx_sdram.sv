// The Lynx's 64 KB of RAM and the cartridge in the CYC1000's SDRAM (4 banks x 4096 rows x
// 256 columns x 16 bit), CAS latency 2, single words.
//
// The core expects a block RAM enabled by ce, one access every 4 clocks. Each group of 4
// clocks is one SDRAM slot (62.5 ns, tRC is 60 ns) that starts with slot, 2 clocks before ce;
// the core's address only changes with ce, so it is already stable:
//
//     clk   command             core
//      0    ACTIVE or REFRESH
//      1    READ or WRITE
//      2                        ce: a block RAM would sample the address here
//      3    PRECHARGE
//      4    (next slot)         DQ captured
//      5                        ram_dout
//      6                        ce: the core takes the data
//
// Slots the core does not need (same address again) serve refresh, downloads and cartridge
// reads. A refresh that cannot wait any longer takes the core's slot and skips its ce (stall).

module lynx_sdram #(
    parameter CLK_HZ = 64_000_000
) (
    input clk,
    input init,
    output ready,

    inout [15:0] SDRAM_DQ,
    output reg [11:0] SDRAM_A,
    output reg [1:0] SDRAM_BA,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output SDRAM_nCS,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_nWE,
    output SDRAM_CKE,

    // Lynx RAM
    input slot,
    input ram_en,
    input [15:0] ram_addr,
    input ram_we,
    input [7:0] ram_din,
    output reg [7:0] ram_dout,
    output reg ram_stall,

    // Lynx RAM, second write port (BS93 files)
    input ramb_we,
    input [15:0] ramb_addr,
    input [7:0] ramb_din,

    // cartridge download
    input cart_we,
    input [19:1] cart_waddr,
    input [15:0] cart_din,

    // cartridge reads
    input cart_rd,
    input [19:1] cart_raddr,
    output [15:0] cart_dout,
    output reg cart_ack
);

    localparam INIT_SLOTS = CLK_HZ/4/4000;         // 250 us
    localparam RFSH_CLKS = CLK_HZ/64102 - 1;       // 64 ms / 4096 rows
    localparam RFSH_URGENT = 3'd4;                 // refreshes owed before stalling the core
    localparam MODE = 12'b00_1_00_010_0_000;       // single writes, CL2, sequential, BL1

    localparam CMD_NOP = 4'b0111;
    localparam CMD_ACTIVE = 4'b0011;
    localparam CMD_READ = 4'b0101;
    localparam CMD_WRITE = 4'b0100;
    localparam CMD_PRECHARGE = 4'b0010;
    localparam CMD_REFRESH = 4'b0001;
    localparam CMD_LOAD_MODE = 4'b0000;

    localparam BANK_RAM = 2'd3;

    reg [15:0] dq_out;
    reg [15:0] dq_in;
    reg dq_oe = 1'b0;
    assign SDRAM_DQ = dq_oe ? dq_out : 16'hzzzz;

    reg [3:0] cmd = CMD_NOP;
    assign SDRAM_nCS = cmd[3];
    assign SDRAM_nRAS = cmd[2];
    assign SDRAM_nCAS = cmd[1];
    assign SDRAM_nWE = cmd[0];
    assign SDRAM_CKE = 1'b1;

    // refresh timer
    reg [10:0] rfsh_cnt = 11'd0;
    reg [2:0] rfsh_owed = 3'd0;
    wire rfsh_tick = rfsh_cnt == RFSH_CLKS[10:0];
    reg rfsh_take;

    reg [12:0] init_cnt = 13'd0;
    reg init_done = 1'b0;
    assign ready = init_done;

    // BS93 bytes come in pairs
    reg [23:0] b_fifo[3:0];
    reg [1:0] b_wptr = 2'd0;
    reg [1:0] b_rptr = 2'd0;
    wire [23:0] b_head = b_fifo[b_rptr];

    reg cart_wr_pend = 1'b0;
    reg [19:1] cart_waddr_l;
    reg [15:0] cart_din_l;
    reg cart_rd_pend = 1'b0;
    reg [19:1] cart_raddr_l;

    // last core access, its result is in ram_dout
    reg last_valid = 1'b0;
    reg [15:0] last_addr;
    reg hit;

    // access in the current slot
    reg [2:0] step = 3'd0;
    reg acc = 1'b0;
    reg acc_we;
    reg [1:0] acc_be;
    reg [15:0] acc_data;
    reg [7:0] acc_col;

    // data of the previous slot
    reg rd_ram = 1'b0;
    reg rd_cart = 1'b0;
    reg rd_write;
    reg rd_hi;
    reg [7:0] rd_wdata;
    reg rd_ram_d = 1'b0;
    reg rd_write_d;
    reg rd_hi_d;
    reg [7:0] rd_wdata_d;

    assign cart_dout = dq_in;

    always @(posedge clk) begin
        cmd <= CMD_NOP;
        dq_oe <= 1'b0;
        dq_in <= SDRAM_DQ;
        SDRAM_DQML <= 1'b0;
        SDRAM_DQMH <= 1'b0;
        rfsh_take = 1'b0;
        cart_ack <= 1'b0;

        step <= slot ? 3'd1 : {step[1:0], 1'b0};

        // registered: the core's address is stable for 2 clocks before the slot
        hit <= last_valid && ram_addr == last_addr && !ram_we;

        rfsh_cnt <= rfsh_tick ? 11'd0 : rfsh_cnt + 11'd1;

        if (ramb_we) begin
            b_fifo[b_wptr] <= {ramb_addr, ramb_din};
            b_wptr <= b_wptr + 2'd1;
        end
        if (cart_we) begin
            cart_wr_pend <= 1'b1;
            cart_waddr_l <= cart_waddr;
            cart_din_l <= cart_din;
        end
        if (cart_rd) begin
            cart_rd_pend <= 1'b1;
            cart_raddr_l <= cart_raddr;
        end

        if (!init_done) begin
            ram_stall <= 1'b1;
            if (slot) begin
                init_cnt <= init_cnt + 13'd1;
                if (init_cnt == INIT_SLOTS) begin
                    cmd <= CMD_PRECHARGE;
                    SDRAM_A[10] <= 1'b1;
                end
                if (init_cnt > INIT_SLOTS && init_cnt <= INIT_SLOTS + 8) begin
                    cmd <= CMD_REFRESH;
                end
                if (init_cnt == INIT_SLOTS + 9) begin
                    cmd <= CMD_LOAD_MODE;
                    SDRAM_A <= MODE;
                    SDRAM_BA <= 2'b00;
                end
                if (init_cnt == INIT_SLOTS + 10) begin
                    init_done <= 1'b1;
                end
            end
        end else if (slot) begin
            acc <= 1'b0;
            acc_we <= 1'b0;
            rd_ram <= 1'b0;
            rd_cart <= 1'b0;
            ram_stall <= 1'b0;

            if (rfsh_owed >= RFSH_URGENT) begin
                cmd <= CMD_REFRESH;
                rfsh_take = 1'b1;
                ram_stall <= ram_en & ~hit;
            end else if (ram_en & ~hit) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= BANK_RAM;
                SDRAM_A <= {5'd0, ram_addr[15:9]};
                acc <= 1'b1;
                acc_we <= ram_we;
                acc_be <= {ram_addr[0], ~ram_addr[0]};
                acc_data <= {ram_din, ram_din};
                acc_col <= ram_addr[8:1];
                rd_ram <= 1'b1;
                last_valid <= 1'b1;
                last_addr <= ram_addr;
            end else if (rfsh_owed != 3'd0) begin
                cmd <= CMD_REFRESH;
                rfsh_take = 1'b1;
            end else if (b_wptr != b_rptr) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= BANK_RAM;
                SDRAM_A <= {5'd0, b_head[23:17]};
                acc <= 1'b1;
                acc_we <= 1'b1;
                acc_be <= {b_head[8], ~b_head[8]};
                acc_data <= {b_head[7:0], b_head[7:0]};
                acc_col <= b_head[16:9];
                b_rptr <= b_rptr + 2'd1;
                last_valid <= 1'b0;
            end else if (cart_wr_pend) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= 2'd0;
                SDRAM_A <= {1'b0, cart_waddr_l[19:9]};
                acc <= 1'b1;
                acc_we <= 1'b1;
                acc_be <= 2'b11;
                acc_data <= cart_din_l;
                acc_col <= cart_waddr_l[8:1];
                cart_wr_pend <= cart_we;
            end else if (cart_rd_pend) begin
                cmd <= CMD_ACTIVE;
                SDRAM_BA <= 2'd0;
                SDRAM_A <= {1'b0, cart_raddr_l[19:9]};
                acc <= 1'b1;
                acc_col <= cart_raddr_l[8:1];
                rd_cart <= 1'b1;
                cart_rd_pend <= cart_rd;
            end

            rd_write <= ram_we;
            rd_hi <= ram_addr[0];
            rd_wdata <= ram_din;

            rd_ram_d <= rd_ram;
            rd_write_d <= rd_write;
            rd_hi_d <= rd_hi;
            rd_wdata_d <= rd_wdata;
        end else if (step[0]) begin
            if (acc) begin
                cmd <= acc_we ? CMD_WRITE : CMD_READ;
                SDRAM_A <= {4'b0000, acc_col};
                if (acc_we) begin
                    dq_out <= acc_data;
                    dq_oe <= 1'b1;
                    {SDRAM_DQMH, SDRAM_DQML} <= ~acc_be;
                end
            end
            // dq_in holds the read of the previous slot; after a write, the byte written
            if (rd_ram_d) begin
                ram_dout <= rd_write_d ? rd_wdata_d : rd_hi_d ? dq_in[15:8] : dq_in[7:0];
            end
        end else if (step[2]) begin
            if (acc) begin
                cmd <= CMD_PRECHARGE;
                SDRAM_A[10] <= 1'b1;
            end
        end

        // dq_in is valid for one clock after this one
        if (slot) begin
            cart_ack <= rd_cart;
        end

        if (!init_done) begin
            rfsh_owed <= 3'd0;
        end else if (rfsh_tick & ~rfsh_take) begin
            rfsh_owed <= rfsh_owed + 3'd1;
        end else if (~rfsh_tick & rfsh_take) begin
            rfsh_owed <= rfsh_owed - 3'd1;
        end

        if (init) begin
            init_done <= 1'b0;
            init_cnt <= 13'd0;
            last_valid <= 1'b0;
            cart_wr_pend <= 1'b0;
            cart_rd_pend <= 1'b0;
            acc <= 1'b0;
        end
    end

endmodule
