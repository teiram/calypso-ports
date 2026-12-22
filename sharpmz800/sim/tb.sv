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
    output [3:0] color,
    output [10:0] hpos,
    output [8:0] vpos,

    input line_on,
    input line_in,
    input mode_switch,
    input [5:0] joy_a,

    input qd_on,
    input qd_mounted,
    output [31:0] sd_lba,
    output [2:0] sd_rd,
    output [2:0] sd_wr,
    input [1:0] fd_mounted,
    input [63:0] fd_size,
    input fd_fast,
    output fd_motor,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    output qd_motor,
    input [12:0] vram_addr,
    output [31:0] vram,
    output [3:0] dmd,

    output sound,
    output [13:0] psg,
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

    initial begin
        mem_cnt = 0;
        $readmemh("ram.hex", mem);
    end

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
    wire [3:0] kb_row;
    wire stopped;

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

    // the head gets to the data sooner
    machine #(
        .QD_LEAD_MS(200))
    machine(
        .clk(clk),
        .reset(reset),
        .pause(load_tape),
        .mode_switch(mode_switch),
        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .addr(cpu_addr),
        .mem_din(mem_din),
        .mem_dout(mem_dout),
        .mem_free(mem_free),
        .kb_row(kb_row),
        .kb_keys(kb_keys),
        .play_key(~stopped | line_on),
        .tape_in(line_on ? line_in : tape_level),
        .motor(motor),
        .tape_out(tape_out),
        .joy_a(joy_a),
        .joy_b(6'd0),
        .qd_on(qd_on),
        .qd_mounted(qd_mounted),
        .qd_size(64'd81920),
        .sd_lba(qd_lba),
        .sd_rd(qd_rd),
        .sd_wr(qd_wr),
        .sd_ack(qd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(qd_din),
        .sd_buff_wr(sd_buff_wr),
        .fd_on(|fd_in),
        .fd_fast(fd_fast),
        .fd_mounted(fd_mounted),
        .fd_size(fd_size),
        .fd_lba(fd_lba),
        .fd_rd(fd_rd),
        .fd_wr(fd_wr),
        .fd_ack(fd_ack),
        .fd_buff_din(fd_din),
        .fd_motor(fd_motor),
        .sound(sound),
        .psg(psg),
        .hs(hs),
        .vs(vs),
        .hb(),
        .vb(),
        .color(color)
    );

    wire [31:0] qd_lba;
    wire [31:0] fd_lba;
    wire qd_rd;
    wire qd_wr;
    wire qd_ack;
    wire [1:0] fd_rd;
    wire [1:0] fd_wr;
    wire fd_ack;
    wire [7:0] qd_din;
    wire [7:0] fd_din;
    reg [1:0] fd_in = 2'd0;

    always @(posedge clk)
        fd_in <= fd_in | fd_mounted;

    sd_mux sd_mux(
        .clk(clk),
        .qd_lba(qd_lba),
        .qd_rd(qd_rd),
        .qd_wr(qd_wr),
        .qd_din(qd_din),
        .qd_ack(qd_ack),
        .fd_lba(fd_lba),
        .fd_rd(fd_rd),
        .fd_wr(fd_wr),
        .fd_din(fd_din),
        .fd_ack(fd_ack),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_din(sd_buff_din),
        .sd_ack(sd_ack)
    );

    assign qd_motor = machine.quickdisk.motor;
    assign vram = {machine.gdg.planes[3].plane.mem[vram_addr], machine.gdg.planes[2].plane.mem[vram_addr],
                   machine.gdg.planes[1].plane.mem[vram_addr], machine.gdg.planes[0].plane.mem[vram_addr]};
    assign dmd = machine.dmd;
    assign hpos = machine.gdg.h;
    assign vpos = machine.gdg.v;

    keyboard keyboard(
        .clk(clk),
        .reset(reset),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .row(kb_row),
        .keys(kb_keys)
    );

    tape tape(
        .clk(clk),
        .reset(reset),
        .download(load_tape),
        .wr(dl_wr),
        .din(dl_data),
        .rewind(1'b0),
        .motor(motor),
        .load_wr(tape_wr),
        .load_addr(tape_waddr),
        .load_din(tape_din),
        .mem_rd(tape_rd),
        .mem_addr(tape_addr),
        .mem_dout(tape_q),
        .mem_valid(tape_valid),
        .playing(playing),
        .stopped(stopped),
        .data(tape_level)
    );

    // the CPU takes a byte before its read is done
    reg pend;
    always @(posedge clk) begin
        if (mem_rd) pend <= 1'b1;
        else if (memory.owner == 0 & memory.busy == 5 & sdram_rd) pend <= 1'b0;
    end
    assign late = machine.rd_end & pend & machine.ram_sel;
    assign fetch = ~machine.m1_n & machine.old_m1_n;
    assign addr = cpu_addr;

endmodule
