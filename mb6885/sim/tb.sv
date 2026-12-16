// The computer, the keyboard and the tape, with the SDRAM as a plain memory

module tb(
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input download,
    input dl_wr,
    input [7:0] dl_data,

    output ce_pix,
    output hs,
    output vs,
    output hb,
    output vb,
    output r,
    output g,
    output b,
    output motor,
    output playing,
    output tape_out,
    output [4:0] dac,
    output fetch,
    output [15:0] addr,
    output [7:0] opcode,
    output cpu_cen,
    output cen,
    output [7:0] acca,
    output tape_data
);

    reg [7:0] mem[8388608];
    reg [7:0] mem_q;
    wire [22:0] sdram_addr;
    wire sdram_rd;
    wire sdram_we;
    wire [7:0] sdram_din;

    always @(posedge clk) begin
        if (sdram_we)
            mem[sdram_addr] <= sdram_din;
        if (sdram_rd)
            mem_q <= mem[sdram_addr];
    end

    wire [22:0] tape_addr;
    wire tape_rd;
    wire tape_wr;
    wire [7:0] tape_din;
    wire tape_slot;
    wire [3:0] kb_column;
    wire [7:0] kb_keys;
    wire break_key;

    machine machine(
        .clk(clk),
        .reset(reset),
        .ce_pix(ce_pix),
        .sdram_addr(sdram_addr),
        .sdram_rd(sdram_rd),
        .sdram_we(sdram_we),
        .sdram_din(sdram_din),
        .sdram_dout(mem_q),
        .tape_addr(tape_addr),
        .tape_rd(tape_rd),
        .tape_wr(tape_wr),
        .tape_din(tape_din),
        .tape_slot(tape_slot),
        .tape_data(tape_data),
        .motor(motor),
        .tape_out(tape_out),
        .kb_column(kb_column),
        .kb_keys(kb_keys),
        .break_key(break_key),
        .dac(dac),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .r(r),
        .g(g),
        .b(b)
    );

    tape tape(
        .clk(clk),
        .reset(reset),
        .download(download),
        .wr(dl_wr),
        .din(dl_data),
        .rewind(1'b0),
        .motor(motor),
        .use_line(1'b0),
        .line_in(1'b0),
        .mem_rd(tape_rd),
        .mem_wr(tape_wr),
        .mem_addr(tape_addr),
        .mem_din(tape_din),
        .mem_dout(mem_q),
        .mem_slot(tape_slot),
        .playing(playing),
        .level(),
        .data(tape_data)
    );

    keyboard keyboard(
        .clk(clk),
        .reset(reset),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .column(kb_column),
        .keys(kb_keys),
        .break_key(break_key)
    );

    reg [15:0] addr_f;
    assign fetch = machine.fetch;
    always @(*) addr_f = machine.addr;
    assign addr = addr_f;
    assign opcode = machine.din;
    assign cpu_cen = machine.cpu_cen;
    assign acca = machine.cpu.acca;
    assign cen = machine.cen;

endmodule
