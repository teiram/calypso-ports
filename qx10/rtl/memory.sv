// SDRAM controller, shared by the CPU, the display and the GDC. The CPU goes first, and waits
// for one operation of the others at most: 12 clocks, of the 24 it has for a read.

module memory(
    input clk, // 64 MHz
    input clk_sys, // 32 MHz, for the requests, of one clock
    input reset,

    input cpu_rd,
    input cpu_wr,
    input [22:0] cpu_addr,
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    // 8 words for the display
    input graph_rd,
    input [22:4] graph_addr,
    output reg [127:0] graph_dout,
    output reg graph_valid,

    // the glow of the phosphor: it reads 8 words, in graph_dout, and writes 4
    input glow_rd,
    input [22:4] glow_raddr,
    output reg glow_valid,
    input glow_wr,
    input [22:3] glow_waddr,
    input [63:0] glow_din,
    output reg glow_done,

    // the characters of the MultiFont card
    input font_rd,
    input [22:0] font_addr,
    output reg [7:0] font_dout,
    input load_wr,
    input [22:0] load_addr,
    input [7:0] load_din,

    // words of the GDC
    input gdc_rd,
    input gdc_wr,
    input [22:1] gdc_addr,
    input [15:0] gdc_din,
    output reg [15:0] gdc_dout,
    output reg gdc_done,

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
    reg gdc_rd_t;
    reg gdc_wr_t;
    reg glow_rd_t;
    reg glow_wr_t;
    reg font_t;
    reg load_t;
    reg [22:0] rd_addr;
    reg [22:0] wr_addr;
    reg [7:0] wr_din;
    reg [22:4] gr_addr;
    reg [22:1] gd_addr;
    reg [15:0] gd_din;
    reg [22:4] gl_raddr;
    reg [22:3] gl_waddr;
    reg [63:0] gl_din;
    reg [22:0] ft_addr;
    reg [22:0] ld_addr;
    reg [7:0] ld_din;

    initial {cpu_rd_t, cpu_wr_t, graph_t, gdc_rd_t, gdc_wr_t, glow_rd_t, glow_wr_t, font_t, load_t} = 9'd0;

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
        if (gdc_rd | gdc_wr) begin
            gdc_rd_t <= gdc_rd_t ^ gdc_rd;
            gdc_wr_t <= gdc_wr_t ^ gdc_wr;
            gd_addr <= gdc_addr;
            gd_din <= gdc_din;
        end
        if (glow_rd) begin
            glow_rd_t <= ~glow_rd_t;
            gl_raddr <= glow_raddr;
        end
        if (glow_wr) begin
            glow_wr_t <= ~glow_wr_t;
            gl_waddr <= glow_waddr;
            gl_din <= glow_din;
        end
        if (font_rd) begin
            font_t <= ~font_t;
            ft_addr <= font_addr;
        end
        if (load_wr) begin
            load_t <= ~load_t;
            ld_addr <= load_addr;
            ld_din <= load_din;
        end
    end

    /////////////////  OPERATIONS  /////////////////

    localparam CPU_RD = 4'd0;
    localparam CPU_WR = 4'd1;
    localparam GRAPH = 4'd2;
    localparam GDC_RD = 4'd3;
    localparam GDC_WR = 4'd4;
    localparam GLOW_RD = 4'd5;
    localparam GLOW_WR = 4'd6;
    localparam FONT = 4'd7;
    localparam LOAD = 4'd8;

    reg [8:0] done; // the toggles of the requests that have started
    wire [8:0] want = {load_t, font_t, glow_wr_t, glow_rd_t, gdc_wr_t, gdc_rd_t, graph_t, cpu_wr_t, cpu_rd_t} ^ done;

    reg [13:0] start; // 200 us and the commands that follow
    reg [9:0] refresh_cnt;
    reg refresh;
    reg [3:0] step;
    reg busy;
    reg [3:0] op;
    reg [22:0] addr;
    reg [15:0] din;
    reg [15:0] dq;
    reg [3:0] graph_in;
    reg from_glow;
    reg gdc_late; // these pulses last two clocks, one of clk_sys
    reg graph_late;
    reg glow_late;
    reg glow_w_late;

    initial begin
        start = 14'd0;
        done = 9'd0;
        command = CMD_NOP;
        sdram_dq_oe = 1'b0;
        busy = 1'b0;
        graph_in = 4'd0;
        refresh = 1'b0;
        refresh_cnt = 10'd0;
    end

    wire write = op == CPU_WR | op == GDC_WR | op == LOAD;

    always @(posedge clk)
        dq <= sdram_dq_i;

    always @(posedge clk) begin
        command <= CMD_NOP;
        sdram_dq_oe <= 1'b0;
        step <= step + 4'd1;
        gdc_late <= gdc_done;
        if (gdc_late)
            gdc_done <= 1'b0;
        graph_late <= graph_valid;
        if (graph_late)
            graph_valid <= 1'b0;
        glow_late <= glow_valid;
        if (glow_late)
            glow_valid <= 1'b0;
        glow_w_late <= glow_done;
        if (glow_w_late)
            glow_done <= 1'b0;
        // the data is in dq 4 clocks after the read
        graph_in <= {graph_in[2:0], 1'b0};
        if (graph_in[3]) begin
            graph_dout <= {dq, graph_dout[127:16]};
            if (~graph_in[2])
                if (from_glow)
                    glow_valid <= 1'b1;
                else
                    graph_valid <= 1'b1;
        end

        if (refresh_cnt == REFRESH) begin
            refresh_cnt <= 10'd0;
            refresh <= 1'b1;
        end else begin
            refresh_cnt <= refresh_cnt + 10'd1;
        end

        if (reset) begin
            start <= 14'd0;
            busy <= 1'b0;
            gdc_done <= 1'b0;
            graph_valid <= 1'b0;
            glow_valid <= 1'b0;
            glow_done <= 1'b0;
            refresh <= 1'b0;
            sdram_a <= 13'd0;
            sdram_ba <= 2'd0;
            done <= {load_t, font_t, glow_wr_t, glow_rd_t, gdc_wr_t, gdc_rd_t, graph_t, cpu_wr_t, cpu_rd_t};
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
            if (|want[1:0] | (~refresh & |want[8:2])) begin
                busy <= 1'b1;
                command <= CMD_ACTIVE;
                if (want[CPU_WR]) begin
                    op <= CPU_WR;
                    done[CPU_WR] <= ~done[CPU_WR];
                    addr <= wr_addr;
                    din <= {wr_din, wr_din};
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
                end else if (want[GDC_WR]) begin
                    op <= GDC_WR;
                    done[GDC_WR] <= ~done[GDC_WR];
                    addr <= {gd_addr, 1'b0};
                    din <= gd_din;
                    {sdram_ba, sdram_a} <= {gd_addr[22:21], 1'b0, gd_addr[20:9]};
                end else if (want[GDC_RD]) begin
                    op <= GDC_RD;
                    done[GDC_RD] <= ~done[GDC_RD];
                    addr <= {gd_addr, 1'b0};
                    {sdram_ba, sdram_a} <= {gd_addr[22:21], 1'b0, gd_addr[20:9]};
                end else if (want[FONT]) begin
                    op <= FONT;
                    done[FONT] <= ~done[FONT];
                    addr <= ft_addr;
                    {sdram_ba, sdram_a} <= {ft_addr[22:21], 1'b0, ft_addr[20:9]};
                end else if (want[LOAD]) begin
                    op <= LOAD;
                    done[LOAD] <= ~done[LOAD];
                    addr <= ld_addr;
                    din <= {ld_din, ld_din};
                    {sdram_ba, sdram_a} <= {ld_addr[22:21], 1'b0, ld_addr[20:9]};
                end else if (want[GLOW_RD]) begin
                    op <= GLOW_RD;
                    done[GLOW_RD] <= ~done[GLOW_RD];
                    addr <= {gl_raddr, 4'd0};
                    {sdram_ba, sdram_a} <= {gl_raddr[22:21], 1'b0, gl_raddr[20:9]};
                end else begin
                    op <= GLOW_WR;
                    done[GLOW_WR] <= ~done[GLOW_WR];
                    addr <= {gl_waddr, 3'd0};
                    {sdram_ba, sdram_a} <= {gl_waddr[22:21], 1'b0, gl_waddr[20:9]};
                end
            end else if (refresh) begin
                refresh <= 1'b0;
                busy <= 1'b1;
                op <= 4'd15;
                command <= CMD_REFRESH;
            end
        end else if (op == 4'd15) begin
            if (step == 4'd5)
                busy <= 1'b0;
        end else if (op == GRAPH | op == GLOW_RD) begin
            // 8 reads in a row
            from_glow <= op == GLOW_RD;
            if (step >= 4'd2 & step <= 4'd9) begin
                command <= CMD_READ;
                graph_in[0] <= 1'b1;
                sdram_a <= {2'b00, step == 4'd9, 2'b00, addr[8:4], step[2:0] - 3'd2};
            end
            if (step == 4'd11)
                busy <= 1'b0;
        end else if (op == GLOW_WR) begin
            // 4 writes in a row
            if (step >= 4'd2 & step <= 4'd5) begin
                command <= CMD_WRITE;
                sdram_a <= {2'b00, step == 4'd5, 2'b00, addr[8:3], step[1:0] - 2'd2};
                sdram_dq_o <= gl_din[{step[1:0] - 2'd2, 4'd0} +: 16];
                sdram_dq_oe <= 1'b1;
            end
            if (step == 4'd9) begin
                busy <= 1'b0;
                glow_done <= 1'b1;
            end
        end else if (write) begin
            if (step == 4'd2) begin
                command <= CMD_WRITE;
                // the masks are in A12 and A11
                sdram_a <= {op == GDC_WR ? 2'b00 : {~addr[0], addr[0]}, 3'b100, addr[8:1]};
                sdram_dq_o <= din;
                sdram_dq_oe <= 1'b1;
            end
            if (step == 4'd6) begin
                busy <= 1'b0;
                gdc_done <= op == GDC_WR;
            end
        end else begin
            if (step == 4'd2) begin
                command <= CMD_READ;
                sdram_a <= {5'b00100, addr[8:1]};
            end
            if (step == 4'd6) begin
                busy <= 1'b0;
                if (op == CPU_RD) begin
                    cpu_dout <= addr[0] ? dq[15:8] : dq[7:0];
                end else if (op == FONT) begin
                    font_dout <= addr[0] ? dq[15:8] : dq[7:0];
                end else begin
                    gdc_dout <= dq;
                    gdc_done <= 1'b1;
                end
            end
        end
    end

endmodule
