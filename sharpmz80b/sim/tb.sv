// The computer, the keyboard, the tape and the arbiter, with a slow memory for the SDRAM

module tb(
    input clk,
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

    input line_on,
    input line_in,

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
    output late
);

    reg [7:0] mem[8388608];
    reg [7:0] mem_q;
    reg [3:0] mem_cnt;
    reg old_rq;
    wire [22:0] sdram_addr;
    wire [7:0] sdram_din;
    wire sdram_rd;
    wire sdram_we;

    initial mem_cnt = 0;

    always @(posedge clk) begin
        old_rq <= sdram_rd | sdram_we;
        if ((sdram_rd | sdram_we) & ~old_rq)
            mem_cnt <= 4'd8; // the worst case, with a refresh
        else if (mem_cnt != 0)
            mem_cnt <= mem_cnt - 4'd1;
        if (mem_cnt == 1) begin
            mem_q <= mem[sdram_addr];
            if (sdram_we)
                mem[sdram_addr] <= sdram_din;
        end
    end

    wire mem_rd, mem_wr, mem_free, tape_rd, tape_valid, tape_wr;
    wire [15:0] cpu_addr;
    wire [7:0] mem_din, mem_dout, tape_q, tape_din, kb_keys;
    wire [22:0] tape_addr, tape_waddr;
    wire [4:0] kb_row;
    wire kb_break_n;
    wire loaded, ended, rewind;
    wire fd_cs, fd_rd, fd_wr, fd_reset;
    wire [2:0] fd_addr;
    wire [7:0] fd_din, fd_dout;

    memory memory(
        .clk(clk),
        .reset(reset & ~load_tape),
        .cpu_rd(mem_rd),
        .cpu_wr(mem_wr),
        .cpu_addr(cpu_addr),
        .cpu_din(mem_din),
        .cpu_dout(mem_dout),
        .free(mem_free),
        .tape_rd(tape_rd),
        .tape_addr(tape_addr),
        .tape_dout(tape_q),
        .tape_valid(tape_valid),
        .load_wr(tape_wr),
        .load_addr(tape_waddr),
        .load_din(tape_din),
        .sdram_addr(sdram_addr),
        .sdram_din(sdram_din),
        .sdram_dout(mem_q),
        .sdram_rd(sdram_rd),
        .sdram_we(sdram_we),
        .sdram_ready(mem_cnt == 0)
    );

    machine machine(
        .clk(clk),
        .reset(reset),
        .pause(load_tape),
        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .mem_addr(cpu_addr),
        .mem_din(mem_din),
        .mem_dout(mem_dout),
        .mem_free(mem_free),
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
        .hb(),
        .vb(),
        .pixel(pixel)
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

    wire [31:0] lba[2];
    wire [7:0] din[2];
    wire [1:0] rds, wrs;
    reg busy, sel;
    wire [1:0] req = rds | wrs;
    always @(posedge clk)
        if (~busy) begin
            if (req != 0 & ~sd_ack) begin
                busy <= 1'b1;
                sel <= ~req[0];
            end
        end else if (~req[sel] & ~sd_ack)
            busy <= 1'b0;
    assign sd_sel = sel;
    assign sd_lba = lba[sel];
    assign sd_rd = busy & rds[sel];
    assign sd_wr = busy & wrs[sel];
    assign sd_buff_din = din[sel];

    floppy floppy(
        .clk(clk),
        .reset(fd_reset),
        .cs(fd_cs),
        .rd(fd_rd),
        .wr(fd_wr),
        .addr(fd_addr),
        .din(fd_din),
        .dout(fd_dout),
        .motor(),
        .img_mounted(img_mounted),
        .img_size({32'd0, img_bytes}),
        .sd_lba(lba),
        .sd_rd(rds),
        .sd_wr(wrs),
        .sd_ack(busy & sd_ack ? (sel ? 2'b10 : 2'b01) : 2'b00),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(din),
        .sd_buff_wr(sd_buff_wr)
    );

    // the CPU takes a byte before its read is done
    reg pend;
    always @(posedge clk) begin
        if (mem_rd) pend <= 1'b1;
        else if (memory.owner == 0 & memory.busy == 5 & sdram_rd) pend <= 1'b0;
    end
    assign late = machine.rd_end & pend & machine.ram_sel;
    assign fetch = ~machine.m1_n & machine.old_m1_n;
    assign addr = machine.addr;

endmodule
