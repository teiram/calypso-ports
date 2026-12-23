// The computer, the keyboard, the tape and the SDRAM controller, with a model of the chip

module tb(
    input clk,
    input clk_sdram, // twice clk
    input clk_pixel, // 25 MHz
    output vga_hs,
    output vga_vs,
    output [11:0] vga,
    input mz2000,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input load_tape,
    input dl_wr,
    input [7:0] dl_data,

    output hs,
    output vs,
    output pixel,
    output [2:0] color,

    input line_on,
    input line_in,

    input fd_fast,
    input [1:0] img_mounted,
    input [31:0] img_bytes,
    output [31:0] sd_lba,
    output sd_rd,
    output sd_wr,
    output sd_sel,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output sound,
    output motor,
    output playing,
    output tape_level,
    output tape_out,
    output fetch,
    output [15:0] addr,
    output late,
    output reg broken // a command out of time
);

    wire [12:0] sa;
    wire [1:0] sba;
    wire ncs, nras, ncas, nwe, dq_oe;
    wire [15:0] dq_o;
    reg [15:0] mem[4194304];
    reg [11:0] open_row[4];
    reg [3:0] opened;
    reg [3:0] closing;
    reg [4:0] age[4]; // since the row was opened, or closed
    reg [4:0] ref_age;
    reg [15:0] out_1, out_2;
    wire [21:0] ma = {sba, open_row[sba], sa[7:0]};
    wire [3:0] cmd = {ncs, nras, ncas, nwe};

    integer b;
    initial begin
        opened = 0;
        broken = 0;
        ref_age = 31;
        for (b = 0; b < 4; b = b + 1) age[b] = 31;
    end

    always @(posedge clk_sdram) begin
        out_2 <= out_1;
        out_1 <= 16'hdead;
        ref_age <= &ref_age ? ref_age : ref_age + 1;
        for (b = 0; b < 4; b = b + 1) age[b] <= &age[b] ? 31 : age[b] + 1;
        case (cmd)
            4'b0011: begin
                // 20 ns after the precharge, 66 after the refresh
                if (opened[sba] | age[sba] < 2 | ref_age < 5) broken <= 1;
                opened[sba] <= 1;
                open_row[sba] <= sa[11:0];
                age[sba] <= 1;
            end
            4'b0101: begin
                if (~opened[sba] | age[sba] < 2) broken <= 1;
                out_1 <= mem[ma];
                if (sa[10]) begin opened[sba] <= 0; age[sba] <= 0; end
            end
            4'b0100: begin
                if (~opened[sba] | age[sba] < 2 | ~dq_oe) broken <= 1;
                if (~sa[11]) mem[ma][7:0] <= dq_o[7:0];
                if (~sa[12]) mem[ma][15:8] <= dq_o[15:8];
                if (sa[10]) begin opened[sba] <= 0; age[sba] <= -2; end
            end
            4'b0001: begin
                if (|opened | ref_age < 5) broken <= 1;
                ref_age <= 1;
            end
            default: ;
        endcase
    end

    wire mem_rd, mem_wr, graph_rd, tape_rd, tape_valid, tape_wr;
    wire [22:4] graph_addr;
    wire [127:0] graph_group;
    wire [22:0] cpu_addr;
    wire [7:0] mem_din, mem_dout, tape_q, tape_din, kb_keys;
    wire [22:0] tape_addr, tape_waddr;
    wire [4:0] kb_row;
    wire kb_break_n;
    wire loaded, ended, rewind;
    wire fd_cs, fd_rd, fd_wr, fd_reset;
    wire [2:0] fd_addr;
    wire [7:0] fd_din, fd_dout;

    memory memory(
        .clk(clk_sdram),
        .clk_sys(clk),
        .reset(1'b0),
        .cpu_rd(mem_rd),
        .cpu_wr(mem_wr),
        .cpu_addr(cpu_addr),
        .cpu_din(mem_din),
        .cpu_dout(mem_dout),
        .graph_rd(graph_rd),
        .graph_addr(graph_addr),
        .graph_dout(graph_group),
        .tape_rd(tape_rd),
        .tape_addr(tape_addr),
        .tape_dout(tape_q),
        .tape_valid(tape_valid),
        .load_wr(tape_wr),
        .load_addr(tape_waddr),
        .load_din(tape_din),
        .sdram_a(sa),
        .sdram_ba(sba),
        .sdram_ncs(ncs),
        .sdram_nras(nras),
        .sdram_ncas(ncas),
        .sdram_nwe(nwe),
        .sdram_dq_o(dq_o),
        .sdram_dq_oe(dq_oe),
        .sdram_dq_i(out_2)
    );

    machine machine(
        .clk(clk),
        .reset(reset),
        .mz2000(mz2000),
        .pause(load_tape),
        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .mem_addr(cpu_addr),
        .mem_din(mem_din),
        .mem_dout(mem_dout),
        .graph_rd(graph_rd),
        .graph_addr(graph_addr),
        .graph_group(graph_group),
        .kb_row(kb_row),
        .kb_keys(kb_keys),
        .kb_break_n(kb_break_n),
        .tape_loaded(loaded | line_on),
        .tape_ended(ended & ~line_on),
        .rewind(rewind),
        .fd_cs(fd_cs),
        .fd_rd(fd_rd),
        .fd_wr(fd_wr),
        .fd_addr(fd_addr),
        .fd_din(fd_din),
        .fd_dout(fd_dout),
        .fd_reset(fd_reset),
        .tape_in(line_on ? line_in : tape_level),
        .motor(motor),
        .tape_out(tape_out),
        .sound(sound),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .pixel(pixel),
        .color(color),
        .ce_dot(ce_dot)
    );

    wire hb, vb, ce_dot;

    vga_lines vga_lines(
        .clk(clk),
        .ce(ce_dot),
        .hblank(hb),
        .vblank(vb),
        .color(mz2000 ? color : {2'b00, pixel}),
        .clk_pixel(clk_pixel),
        .tv(1'b0),
        .mono(mz2000 ? 24'd0 : 24'h33ff66),
        .scanlines(2'd0),
        .hs(vga_hs),
        .vs(vga_vs),
        .hb(),
        .vb(),
        .r(vga[11:8]),
        .g(vga[7:4]),
        .b(vga[3:0])
    );

    keyboard keyboard(
        .clk(clk),
        .reset(reset),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .row(kb_row),
        .keys(kb_keys),
        .break_n(kb_break_n)
    );

    tape tape(
        .clk(clk),
        .reset(reset),
        .download(load_tape),
        .wr(dl_wr),
        .din(dl_data),
        .rewind(rewind),
        .loaded(loaded),
        .ended(ended),
        .motor(motor),
        .load_wr(tape_wr),
        .load_addr(tape_waddr),
        .load_din(tape_din),
        .mem_rd(tape_rd),
        .mem_addr(tape_addr),
        .mem_dout(tape_q),
        .mem_valid(tape_valid),
        .playing(playing),
        .data(tape_level)
    );

    wire [1:0] rds, wrs;
    assign sd_sel = rds[1] | wrs[1];
    assign sd_rd = |rds;
    assign sd_wr = |wrs;

    floppy #(
        .CLK_HZ(32_000_000))
    floppy(
        .clk(clk),
        .reset(fd_reset),
        .fast(fd_fast),
        .sel(fd_cs),
        .rd(fd_rd),
        .wr(fd_wr),
        .addr(fd_addr),
        .din(fd_din),
        .dout(fd_dout),
        .int_n(),
        .motor(),
        .img_mounted(img_mounted),
        .img_size({32'd0, img_bytes}),
        .sd_lba(sd_lba),
        .sd_rd(rds),
        .sd_wr(wrs),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

    // the CPU takes a byte before its read is done, or the video a group
    reg graph_pend;
    always @(posedge clk)
        graph_pend <= graph_rd | (graph_pend & (memory.want[2] | |memory.graph_in | (memory.busy & memory.op == 2)));
    assign late = (machine.rd_end & machine.sdram_sel & (memory.want[0] | (memory.busy & memory.op == 0))) |
                  (graph_rd & graph_pend);
    assign fetch = ~machine.m1_n & machine.old_m1_n;
    assign addr = machine.addr;

endmodule
