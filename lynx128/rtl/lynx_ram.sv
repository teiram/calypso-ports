// The memory of the Lynx 128 in the SDRAM, without waits.
//
// The time is divided in slots of 8 clocks at 96 MHz, two for each T state of the
// Z80 (6 MHz). The first one is for the CPU, the second for the video (one of each
// four), the writes that are left and the refresh.
//
//   clock   read     video     write    refresh
//     0     ACT      ACT       ACT      REF
//     2     RD       RD        WR
//     3              RD
//     5     data     data
//     6              data
//
// - The Z80 writes to any of the banks 1, 2 and 4 at the same time. The SDRAM does it
//   one after the other, and there is time before the next access.
// - The four planes of a character of the video memory are together, two words.
// - CAS latency 2, single accesses with precharge.

module lynx_ram (
    inout [15:0] SDRAM_DQ,
    output reg [11:0] SDRAM_A,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output reg [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_CKE,

    input init,
    input clk,                  // 96 MHz
    input [4:0] ce,             // counter at 48 MHz, 32 for each character
    output ready,

    // CPU, one read at most
    input [15:0] cpu_addr,
    input [7:0] cpu_din,
    input rom_rd,
    input [1:0] rom_page,
    input [2:0] bank_rd,        // banks 4, 2 and 1
    input [2:0] bank_wr,
    output reg [7:0] cpu_dout,

    input [13:0] video_addr,
    output reg [31:0] video_dout,

    // ROM file, in clk / 2
    input load_wr,
    input [14:0] load_addr,
    input [7:0] load_data
);

    localparam [11:0] MODE = {2'b00, 1'b1, 2'b00, 3'd2, 1'b0, 3'b000};
    localparam [3:0] CMD_NOP = 4'b0111;
    localparam [3:0] CMD_ACTIVE = 4'b0011;
    localparam [3:0] CMD_READ = 4'b0101;
    localparam [3:0] CMD_WRITE = 4'b0100;
    localparam [3:0] CMD_PRECHARGE = 4'b0010;
    localparam [3:0] CMD_REFRESH = 4'b0001;
    localparam [3:0] CMD_MODE = 4'b0000;

    localparam [11:0] INIT_SLOTS = 12'd2500;    // 208 us
    localparam [7:0] REFRESH_SLOTS = 8'd120;    // 10 us of 15.6

    reg [3:0] cmd = CMD_NOP;
    assign {SDRAM_nCS, SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = cmd;
    assign SDRAM_CKE = 1'b1;

    reg [15:0] dq_o;
    (* preserve *) reg [15:0] dq_oe = 16'd0;
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : dq
            assign SDRAM_DQ[i] = dq_oe[i] ? dq_o[i] : 1'bZ;
        end
    endgenerate

    reg [15:0] dq_r;
    always @(posedge clk) dq_r <= SDRAM_DQ;

    /////////////////  Time  /////////////////

    // Position in the T state. ce changes with clk / 2, this is the second half
    reg [3:0] pos = 4'd0;
    reg ce0 = 1'b0;
    always @(posedge clk) begin
        ce0 <= ce[0];
        pos <= (ce0 != ce[0]) ? {ce[2:0], 1'b1} : pos + 4'd1;
    end

    wire slot_cpu = (pos == 4'd1);
    wire slot_free = (pos == 4'd9);
    wire [2:0] st = pos[2:0] - 3'd2;

    /////////////////  Start  /////////////////

    reg [11:0] init_cnt = 12'd0;
    reg running = 1'b0;
    assign ready = running;

    always @(posedge clk) begin
        if (init) begin
            init_cnt <= 12'd0;
            running <= 1'b0;
        end else if ((slot_cpu || slot_free) && !running) begin
            init_cnt <= init_cnt + 12'd1;
            running <= (init_cnt == INIT_SLOTS + 12'd12);
        end
    end

    /////////////////  Requests  /////////////////

    // Place in the SDRAM: bank, row, column and byte
    function [22:0] video_place(input [15:0] a);    // plane, character
        video_place = {2'd0, 5'd0, a[13:7], a[6:0], a[15], a[14]};
    endfunction

    function [22:0] other_place(input [1:0] region, input [15:0] a);
        other_place = {2'd1, 3'd0, region, a[15:9], a[8:1], a[0]};
    endfunction

    reg wr_last = 1'b0;
    wire wr_new = slot_cpu && |bank_wr && !wr_last;
    reg [2:0] pend = 3'd0;
    reg [15:0] pend_addr;
    reg [7:0] pend_data;
    wire [2:0] left = wr_new ? bank_wr : pend;
    wire [15:0] left_addr = wr_new ? cpu_addr : pend_addr;

    reg load_last = 1'b0;
    reg load_pend = 1'b0;
    reg [7:0] refresh_cnt = 8'd0;
    reg refresh_due = 1'b0;

    localparam [2:0] OP_NONE = 3'd0;
    localparam [2:0] OP_READ = 3'd1;
    localparam [2:0] OP_VIDEO = 3'd2;
    localparam [2:0] OP_WRITE = 3'd3;
    localparam [2:0] OP_REFRESH = 3'd4;

    wire cpu_rd = rom_rd || |bank_rd;
    reg [2:0] next_op;
    reg [22:0] next_place;
    reg take_load;

    always @(*) begin
        next_op = OP_NONE;
        next_place = other_place(2'd0, {1'b0, load_addr});
        take_load = 1'b0;

        if (slot_free && ce[4:3] == 2'd2) begin
            next_op = OP_VIDEO;
            next_place = video_place({2'b00, video_addr});
        end else if (slot_cpu && cpu_rd) begin
            next_op = OP_READ;
            if (bank_rd[1]) next_place = video_place(cpu_addr);
            else if (rom_rd) next_place = other_place(2'd0, {1'b0, rom_page, cpu_addr[12:0]});
            else if (bank_rd[0]) next_place = other_place(2'd1, cpu_addr);
            else next_place = other_place(2'd2, cpu_addr);
        end else if (|left) begin
            next_op = OP_WRITE;
            if (left[0]) next_place = other_place(2'd1, left_addr);
            else if (left[1]) next_place = video_place(left_addr);
            else next_place = other_place(2'd2, left_addr);
        end else if (load_pend) begin
            next_op = OP_WRITE;
            take_load = 1'b1;
        end else if (refresh_due) begin
            next_op = OP_REFRESH;
        end
    end

    /////////////////  Slots  /////////////////

    reg [2:0] op = OP_NONE;
    reg [7:0] col;
    reg lane;
    reg [7:0] data;

    always @(posedge clk) begin
        cmd <= CMD_NOP;
        dq_oe <= 16'd0;
        {SDRAM_DQMH, SDRAM_DQML} <= 2'b00;

        if (refresh_cnt == REFRESH_SLOTS) refresh_due <= 1'b1;
        load_last <= load_wr;
        if (load_wr && !load_last) load_pend <= 1'b1;

        if (slot_cpu) wr_last <= |bank_wr;

        if (slot_cpu || slot_free) begin
            if (refresh_cnt != REFRESH_SLOTS) refresh_cnt <= refresh_cnt + 8'd1;
            op <= OP_NONE;

            if (running) begin
                op <= next_op;
                {SDRAM_BA, SDRAM_A, col, lane} <= next_place;
                data <= take_load ? load_data : wr_new ? cpu_din : pend_data;

                if (wr_new) begin
                    pend_addr <= cpu_addr;
                    pend_data <= cpu_din;
                    pend <= bank_wr;
                end
                if (next_op == OP_WRITE) begin
                    cmd <= CMD_ACTIVE;
                    if (take_load) load_pend <= 1'b0;
                    else pend <= left & (left - 3'd1);
                end
                if (next_op == OP_READ || next_op == OP_VIDEO) cmd <= CMD_ACTIVE;
                if (next_op == OP_REFRESH) begin
                    cmd <= CMD_REFRESH;
                    refresh_cnt <= 8'd0;
                    refresh_due <= 1'b0;
                end
            end else begin
                SDRAM_A <= MODE;
                SDRAM_BA <= 2'd0;
                if (init_cnt == INIT_SLOTS) begin
                    cmd <= CMD_PRECHARGE;
                    SDRAM_A <= 12'h400;
                end
                if (init_cnt > INIT_SLOTS && init_cnt <= INIT_SLOTS + 12'd8) cmd <= CMD_REFRESH;
                if (init_cnt == INIT_SLOTS + 12'd10) cmd <= CMD_MODE;
            end
        end

        if (st == 3'd1) begin
            if (op == OP_WRITE) begin
                cmd <= CMD_WRITE;
                SDRAM_A <= {4'b0100, col};
                {SDRAM_DQMH, SDRAM_DQML} <= {~lane, lane};
                dq_o <= {data, data};
                dq_oe <= 16'hFFFF;
            end
            if (op == OP_READ || op == OP_VIDEO) begin
                cmd <= CMD_READ;
                SDRAM_A <= {1'b0, op == OP_READ, 2'b00, col};
            end
        end
        if (st == 3'd2 && op == OP_VIDEO) begin
            cmd <= CMD_READ;
            SDRAM_A <= {4'b0100, col[7:1], 1'b1};
        end

        if (st == 3'd5 && op == OP_READ) cpu_dout <= lane ? dq_r[15:8] : dq_r[7:0];
        if (st == 3'd5 && op == OP_VIDEO) video_dout[15:0] <= dq_r;
        if (st == 3'd6 && op == OP_VIDEO) video_dout[31:16] <= dq_r;
    end

endmodule
