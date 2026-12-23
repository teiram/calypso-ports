// Sharp MZ-80B, with two pages of graphics, and MZ-2000, with three. Both have 64 KB of RAM.

module machine(
    input clk, // 32 MHz, 8 times the CPU and twice the dot clock
    input reset,
    input mz2000,
    input pause,

    // SDRAM, through the arbiter
    output mem_rd,
    output mem_wr,
    output [22:0] mem_addr,
    output [7:0] mem_din,
    input [7:0] mem_dout,
    output graph_rd,
    output [22:4] graph_addr,
    input [127:0] graph_group,

    output [4:0] kb_row,
    input [7:0] kb_keys,
    input kb_break_n,

    input tape_loaded,
    input tape_ended,
    input tape_in,
    output reg motor,
    output reg rewind,
    output tape_out,

    output fd_cs,
    output fd_rd,
    output fd_wr,
    output [2:0] fd_addr,
    output [7:0] fd_din,
    input [7:0] fd_dout,
    output fd_reset,

    output sound,

    output hs,
    output vs,
    output hb,
    output vb,
    output pixel,
    output [2:0] color,
    output ce_dot
);

    /////////////////  RESET  /////////////////

    // PC3 low starts the IPL, and PC1 the program in the RAM, with a reset of the CPU alone
    wire [7:0] pc;
    reg old_pc1;
    reg boot; // the IPL is in the memory
    reg [18:0] ipl_cnt;
    reg [6:0] cpu_cnt;
    wire ipl = &ipl_cnt; // 16 ms
    wire reset_all = reset | ipl;

    always @(posedge clk) begin
        old_pc1 <= pc[1];
        ipl_cnt <= reset | ipl | pc[3] ? 19'd0 : ipl_cnt + 19'd1;
        if (cpu_cnt != 7'd0)
            cpu_cnt <= cpu_cnt - 7'd1;
        if (reset_all) begin
            boot <= 1'b1;
            cpu_cnt <= 7'd127;
            old_pc1 <= 1'b1;
        end else if (pc[1] & ~old_pc1) begin
            boot <= 1'b0;
            cpu_cnt <= 7'd127;
        end
    end

    assign fd_reset = reset_all;

    /////////////////  CPU  /////////////////

    reg [2:0] div;
    wire cen_p = div == 3'd0 & ~pause;
    wire cen_n = div == 3'd4 & ~pause;

    initial div = 3'd0;

    always @(posedge clk)
        if (~pause)
            div <= div + 3'd1;

    wire [15:0] addr;
    wire m1_n;
    wire mreq_n;
    wire iorq_n;
    wire rd_n;
    wire wr_n;
    wire rfsh_n;
    wire wait_n;
    wire [7:0] dout;
    reg [7:0] din;

    T80pa cpu(
        .RESET_n(cpu_cnt == 7'd0),
        .CLK(clk),
        .CEN_p(cen_p),
        .CEN_n(cen_n),
        .WAIT_n(wait_n),
        .INT_n(1'b1),
        .NMI_n(1'b1),
        .BUSRQ_n(1'b1),
        .M1_n(m1_n),
        .MREQ_n(mreq_n),
        .IORQ_n(iorq_n),
        .RD_n(rd_n),
        .WR_n(wr_n),
        .RFSH_n(rfsh_n),
        .HALT_n(),
        .BUSAK_n(),
        .A(addr),
        .DI(din),
        .DO(dout)
    );

    reg old_m1_n;
    reg old_rd;
    reg old_wr;
    reg old_io_rd;
    reg old_io_wr;
    wire rd = ~mreq_n & ~rd_n;
    wire wr = ~mreq_n & ~wr_n;
    // the CPU lowers IORQ too in the first fetch after a reset
    wire io = ~iorq_n & mreq_n & m1_n;
    wire io_rd = io & ~rd_n;
    wire io_wr = io & ~wr_n;
    wire wr_stb = wr & ~old_wr;
    wire rd_end = ~rd & old_rd;
    wire io_wr_stb = io_wr & ~old_io_wr;
    wire io_rd_end = ~io_rd & old_io_rd;

    always @(posedge clk) begin
        // M1 is low in the reset: the first fetch is also read from the RAM
        old_m1_n <= m1_n | cpu_cnt != 7'd0;
        old_rd <= rd;
        old_wr <= wr;
        old_io_rd <= io_rd;
        old_io_wr <= io_wr;
    end

    /////////////////  BANKS  /////////////////

    // The video RAM is over the RAM: in the MZ-80B at D000 and E000 or at 5000 and 6000, in the
    // MZ-2000 the characters at D000 or the graphics at C000
    reg [7:0] pio_a;
    wire video_on = pio_a[7] & addr[14] & addr[15] == (mz2000 | ~pio_a[6]);
    wire text_sel = video_on & addr[13:12] == 2'b01 & (~mz2000 | pio_a[6]);
    wire graph_sel = video_on & (mz2000 ? ~pio_a[6] : addr[13]);
    wire rom_sel = boot & addr[15:11] == 5'd0;
    wire ram_sel = ~text_sel & ~graph_sel & (~boot | addr[15]);

    /////////////////  MEMORY  /////////////////

    reg [7:0] rom[4096];
    reg [7:0] rom_q;
    reg [7:0] chars[2048];
    reg [7:0] chars_q;
    reg [7:0] char;
    reg [7:0] cgrom[4096];
    reg [7:0] font;
    wire [10:0] char_addr;
    wire [2:0] row;
    wire [13:2] graph_offset;
    reg [1:0] bank; // page of the CPU, from 1, or none
    reg [2:0] pages; // shown
    reg graph_off; // in the monitor of the MZ-2000
    reg graph_first;
    reg [2:0] char_color;
    reg [2:0] back_color;

    // The known dump of the MZ-2000 IPL has a wrong byte, D8 at 3DB. It is DB, as in the MZ-80B
    // and the MZ-2200.
    initial $readmemh("rom/ipl.hex", rom);
    initial $readmemh("rom/cgrom.hex", cgrom);

    always @(posedge clk)
        rom_q <= rom[{mz2000, addr[10:0]}];

    always @(posedge clk) begin
        if (wr_stb & text_sel)
            chars[addr[10:0]] <= dout;
        chars_q <= chars[addr[10:0]];
    end

    always @(posedge clk)
        char <= chars[char_addr];

    always @(posedge clk)
        font <= cgrom[{mz2000, char, row}];

    // The IPL sees at 8000 the RAM that will be at 0000. The graphics are also in the SDRAM, with
    // the bytes of the pages together.
    localparam GRAPH = 7'b0001000;
    wire graph_on = graph_sel & bank != 2'd0;
    wire sdram_sel = ram_sel | graph_on;
    wire [1:0] plane = bank - 2'd1;

    assign mem_rd = (~m1_n & old_m1_n & sdram_sel) | (rd & ~old_rd & m1_n & sdram_sel);
    assign mem_wr = wr_stb & sdram_sel;
    assign mem_addr = graph_sel ? {GRAPH, addr[13] & mz2000, addr[12:0], plane} : {7'd0, addr[15] & ~boot, addr[14:0]};
    assign graph_addr = {GRAPH, graph_offset};
    assign mem_din = dout;

    // the CPU waits for the horizontal blanking, in every line
    wire hblk;
    wire vblk;

    assign wait_n = ~(~mreq_n & rfsh_n & (text_sel | graph_sel) & ~hblk);

    /////////////////  I/O  /////////////////

    wire ppi_cs = addr[7:2] == 6'b111000; // E0
    wire pit_cs = addr[7:2] == 6'b111001; // E4
    wire pio_cs = addr[7:2] == 6'b111010; // E8
    wire gate_cs = addr[7:2] == 6'b111100; // F0
    wire graph_cs = addr[7:2] == 6'b111101; // F4
    wire [7:0] ppi_dout;
    wire [7:0] pit_dout;
    wire [7:0] pio_dout = ~addr[1] ? pio_a : kb_keys;
    wire [7:0] pa;

    assign fd_cs = addr[7:3] == 5'b11011; // D8
    assign fd_rd = io_rd;
    assign fd_wr = io_wr;
    assign fd_addr = addr[2:0];
    assign fd_din = dout;

    always @(*) begin
        if (io) begin
            if (ppi_cs)
                din = ppi_dout;
            else if (pit_cs)
                din = pit_dout;
            else if (pio_cs & ~addr[0])
                din = pio_dout;
            else if (fd_cs)
                din = fd_dout;
            else
                din = 8'hff;
        end else if (rom_sel)
            din = rom_q;
        else if (text_sel)
            din = chars_q;
        else if (sdram_sel)
            din = mem_dout;
        else
            din = 8'hff;
    end

    // PIO: port A is always an output and port B the keys
    assign kb_row = pio_a[4:0];

    always @(posedge clk) begin
        if (reset_all) begin
            pio_a <= 8'd0;
            bank <= ~mz2000;
            pages <= 3'd0;
            graph_off <= 1'b0;
            graph_first <= 1'b0;
            char_color <= 3'd7;
            back_color <= 3'd0;
        end else if (io_wr_stb) begin
            if (pio_cs & addr[1:0] == 2'd0)
                pio_a <= dout;
            if (graph_cs & ~mz2000) begin
                bank <= dout[0] ? 2'd2 : 2'd1;
                pages <= {1'b0, dout[2:1]};
            end else if (graph_cs) begin
                case (addr[1:0])
                    2'd0: back_color <= dout[2:0];
                    2'd1: {graph_first, char_color} <= dout[3:0];
                    2'd2: {graph_off, pages} <= dout[3:0];
                    default: bank <= dout[1:0];
                endcase
            end
        end
    end

    ppi ppi(
        .clk(clk),
        .reset(reset_all),
        .cs(ppi_cs),
        .wr(io_wr_stb),
        .addr(addr[1:0]),
        .din(dout),
        .dout(ppi_dout),
        .pa(pa),
        .pb_in({kb_break_n, tape_in & motor, ~tape_loaded, 1'b1, tape_ended, 2'b11, ~vblk}),
        .pc_in(8'hff),
        .pc(pc)
    );

    assign sound = pc[2];
    assign tape_out = pc[7];

    wire [8:0] divider;
    wire [2:0] pit_out;
    reg [4:0] gate_cnt;

    initial gate_cnt = 5'd0;

    always @(posedge clk) begin
        if (io_wr_stb & gate_cs)
            gate_cnt <= 5'd31;
        else if (gate_cnt != 5'd0)
            gate_cnt <= gate_cnt - 5'd1;
    end

    // clock of 31250 Hz
    pit pit(
        .clk(clk),
        .reset(reset_all),
        .cs(pit_cs),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .addr(addr[1:0]),
        .din(dout),
        .dout(pit_dout),
        .count_clk({pit_out[1], pit_out[0], divider[7]}),
        .gate({1'b1, {2{gate_cnt == 5'd0}}}),
        .out(pit_out)
    );

    /////////////////  RECORDER  /////////////////

    reg [3:0] old_pa;
    reg old_pc5;
    reg forward; // only in the MZ-80B, the MZ-2000 has a signal for each direction

    always @(posedge clk) begin
        old_pa <= pa[3:0];
        old_pc5 <= pc[5];
        rewind <= 1'b0;
        if (reset_all) begin
            motor <= 1'b0;
            forward <= 1'b1;
            old_pa <= 4'hf;
            old_pc5 <= 1'b1;
        end else begin
            if (pc[5] & ~old_pc5)
                forward <= pa[1];
            if (pa[0] & ~old_pa[0]) begin
                motor <= 1'b0;
                rewind <= mz2000 | ~forward;
            end
            if (pa[2] & ~old_pa[2])
                motor <= tape_loaded;
            if ((pa[3] & ~old_pa[3]) | tape_ended)
                motor <= 1'b0;
        end
    end

    /////////////////  VIDEO  /////////////////

    video video(
        .clk(clk),
        .mz2000(mz2000),
        .wide(pio_a[5]),
        .char_addr(char_addr),
        .row(row),
        .font(font),
        .graph_rd(graph_rd),
        .graph_addr(graph_offset),
        .graph_group(graph_group),
        .enable(~pc[0]),
        .reverse(~pa[4]),
        .pages(pages),
        .graph_off(graph_off),
        .graph_first(graph_first),
        .char_color(char_color),
        .back_color(back_color),
        .divider(divider),
        .hblk(hblk),
        .vblk(vblk),
        .hs(hs),
        .vs(vs),
        .pixel(pixel),
        .color(color),
        .ce_dot(ce_dot)
    );

    assign hb = hblk;
    assign vb = vblk;

endmodule
