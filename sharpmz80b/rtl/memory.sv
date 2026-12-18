// SDRAM controller, shared by the CPU, the graphics and the tape. The CPU goes first, and waits
// for one operation of the others at most: 12 clocks, of the 32 it has for a read.

module memory(
    input clk, // 64 MHz
    input clk_sys, // 32 MHz, for the requests, of one clock
    input reset,

    input cpu_rd,
    input cpu_wr,
    input [22:0] cpu_addr,
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    // 4 groups of 4 bytes
    input graph_rd,
    input [22:4] graph_addr,
    output reg [127:0] graph_dout,

    input tape_rd,
    input [22:0] tape_addr,
    output reg [7:0] tape_dout,
    output reg tape_valid,

    input load_wr,
    input [22:0] load_addr,
    input [7:0] load_din,

    output reg [12:0] sdram_a,
    output reg [1:0] sdram_ba,
    output sdram_ncs,
    output sdram_nras,
    output sdram_ncas,
    output sdram_nwe,
    output reg [15:0] sdram_dq_o,
    output reg sdram_dq_oe,
    input [15:0] sdram_dq_i
);

    localparam CMD_NOP = 4'b0111;
    localparam CMD_ACTIVE = 4'b0011;
    localparam CMD_READ = 4'b0101;
    localparam CMD_WRITE = 4'b0100;
    localparam CMD_PRECHARGE = 4'b0010;
    localparam CMD_REFRESH = 4'b0001;
    localparam CMD_MODE = 4'b0000;

    // single accesses, latency of 2
    localparam MODE = 13'b000_1_00_010_0_000;
    localparam REFRESH = 10'd900; // 4096 rows in 64 ms

    reg [3:0] command;
    assign {sdram_ncs, sdram_nras, sdram_ncas, sdram_nwe} = command;

    /////////////////  REQUESTS  /////////////////

    // a toggle for each one, and what it asks for
    reg cpu_rd_t;
    reg cpu_wr_t;
    reg graph_t;
    reg tape_t;
    reg load_t;
    reg [22:0] rd_addr;
    reg [22:0] wr_addr;
    reg [7:0] wr_din;
    reg [22:4] gr_addr;
    reg [22:0] tp_addr;
    reg [22:0] ld_addr;
    reg [7:0] ld_din;

    initial {cpu_rd_t, cpu_wr_t, graph_t, tape_t, load_t} = 5'd0;

    always @(posedge clk_sys) begin
        if (cpu_rd) begin
            cpu_rd_t <= ~cpu_rd_t;
            rd_addr <= cpu_addr;
        end
        if (cpu_wr) begin
            cpu_wr_t <= ~cpu_wr_t;
            wr_addr <= cpu_addr;
            wr_din <= cpu_din;
        end
        if (graph_rd) begin
            graph_t <= ~graph_t;
            gr_addr <= graph_addr;
        end
        if (tape_rd) begin
            tape_t <= ~tape_t;
            tp_addr <= tape_addr;
        end
        if (load_wr) begin
            load_t <= ~load_t;
            ld_addr <= load_addr;
            ld_din <= load_din;
        end
    end

    /////////////////  OPERATIONS  /////////////////

    localparam CPU_RD = 3'd0;
    localparam CPU_WR = 3'd1;
    localparam GRAPH = 3'd2;
    localparam TAPE = 3'd3;
    localparam LOAD = 3'd4;

    reg [4:0] done; // the toggles of the requests that have started
    wire [4:0] want = {load_t, tape_t, graph_t, cpu_wr_t, cpu_rd_t} ^ done;

    reg [13:0] start; // 200 us and the commands that follow
    reg [9:0] refresh_cnt;
    reg refresh;
    reg [3:0] step;
    reg busy;
    reg [2:0] op;
    reg [22:0] addr;
    reg [7:0] din;
    reg [15:0] dq;
    reg [3:0] graph_in;
    reg tape_late; // the pulse lasts two clocks, one of clk_sys

    initial begin
        start = 14'd0;
        done = 5'd0;
        command = CMD_NOP;
        sdram_dq_oe = 1'b0;
        busy = 1'b0;
        graph_in = 4'd0;
        refresh = 1'b0;
        refresh_cnt = 10'd0;
    end

    wire write = op == CPU_WR | op == LOAD;

    always @(posedge clk)
        dq <= sdram_dq_i;

    always @(posedge clk) begin
        command <= CMD_NOP;
        sdram_dq_oe <= 1'b0;
        step <= step + 4'd1;
        tape_late <= tape_valid;
        if (tape_late)
            tape_valid <= 1'b0;
        // the data is in dq 4 clocks after the read
        graph_in <= {graph_in[2:0], 1'b0};
        if (graph_in[3])
            graph_dout <= {dq, graph_dout[127:16]};

        if (refresh_cnt == REFRESH) begin
            refresh_cnt <= 10'd0;
            refresh <= 1'b1;
        end else begin
            refresh_cnt <= refresh_cnt + 10'd1;
        end

        if (reset) begin
            start <= 14'd0;
            busy <= 1'b0;
            tape_valid <= 1'b0;
            refresh <= 1'b0;
            sdram_a <= 13'd0;
            sdram_ba <= 2'd0;
            done <= {load_t, tape_t, graph_t, cpu_wr_t, cpu_rd_t};
        end else if (~&start) begin
            start <= start + 14'd1;
            sdram_a <= 13'd0;
            sdram_ba <= 2'd0;
            if (start == 14'h3f00) begin
                command <= CMD_PRECHARGE;
                sdram_a[10] <= 1'b1;
            end else if (start >= 14'h3f10 & start < 14'h3f90 & start[3:0] == 4'd0) begin
                command <= CMD_REFRESH;
            end else if (start == 14'h3fa0) begin
                command <= CMD_MODE;
                sdram_a <= MODE;
            end
        end else if (~busy) begin
            step <= 4'd1;
            if (|want[1:0] | (~refresh & |want[4:2])) begin
                busy <= 1'b1;
                command <= CMD_ACTIVE;
                if (want[CPU_WR]) begin
                    op <= CPU_WR;
                    done[CPU_WR] <= ~done[CPU_WR];
                    addr <= wr_addr;
                    din <= wr_din;
                    {sdram_ba, sdram_a} <= {wr_addr[22:21], 1'b0, wr_addr[20:9]};
                end else if (want[CPU_RD]) begin
                    op <= CPU_RD;
                    done[CPU_RD] <= ~done[CPU_RD];
                    addr <= rd_addr;
                    {sdram_ba, sdram_a} <= {rd_addr[22:21], 1'b0, rd_addr[20:9]};
                end else if (want[GRAPH]) begin
                    op <= GRAPH;
                    done[GRAPH] <= ~done[GRAPH];
                    addr <= {gr_addr, 4'd0};
                    {sdram_ba, sdram_a} <= {gr_addr[22:21], 1'b0, gr_addr[20:9]};
                end else if (want[LOAD]) begin
                    op <= LOAD;
                    done[LOAD] <= ~done[LOAD];
                    addr <= ld_addr;
                    din <= ld_din;
                    {sdram_ba, sdram_a} <= {ld_addr[22:21], 1'b0, ld_addr[20:9]};
                end else begin
                    op <= TAPE;
                    done[TAPE] <= ~done[TAPE];
                    addr <= tp_addr;
                    {sdram_ba, sdram_a} <= {tp_addr[22:21], 1'b0, tp_addr[20:9]};
                end
            end else if (refresh) begin
                refresh <= 1'b0;
                busy <= 1'b1;
                op <= 3'd7;
                command <= CMD_REFRESH;
            end
        end else if (op == 3'd7) begin
            if (step == 4'd5)
                busy <= 1'b0;
        end else if (op == GRAPH) begin
            // 8 reads in a row
            if (step >= 4'd2 & step <= 4'd9) begin
                command <= CMD_READ;
                graph_in[0] <= 1'b1;
                sdram_a <= {2'b00, step == 4'd9, 2'b00, addr[8:4], step[2:0] - 3'd2};
            end
            if (step == 4'd11)
                busy <= 1'b0;
        end else if (write) begin
            if (step == 4'd2) begin
                command <= CMD_WRITE;
                // the masks are in A12 and A11
                sdram_a <= {~addr[0], addr[0], 3'b100, addr[8:1]};
                sdram_dq_o <= {din, din};
                sdram_dq_oe <= 1'b1;
            end
            if (step == 4'd6)
                busy <= 1'b0;
        end else begin
            if (step == 4'd2) begin
                command <= CMD_READ;
                sdram_a <= {5'b00100, addr[8:1]};
            end
            if (step == 4'd6) begin
                busy <= 1'b0;
                if (op == CPU_RD) begin
                    cpu_dout <= addr[0] ? dq[15:8] : dq[7:0];
                end else begin
                    tape_dout <= addr[0] ? dq[15:8] : dq[7:0];
                    tape_valid <= 1'b1;
                end
            end
        end
    end

endmodule
