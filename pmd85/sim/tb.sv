// The computer, the keyboard, the tape and the arbiter, with a slow memory for the SDRAM

module tb(
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input load_pack,
    input load_tape,
    input dl_wr,
    input [7:0] dl_data,

    input line_on,
    input line_in,

    output hs,
    output vs,
    output hb,
    output vb,
    output [7:0] r,
    output [7:0] g,
    output [7:0] b,
    input [1:0] color_mode,

    output beeper,
    output playing,
    output tape_level,
    output tape_out,
    output [7:0] mif85,
    input mif85_on,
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

    reg [16:0] pack_size;
    reg old_load;
    wire pack_wr = load_pack & dl_wr;
    reg pack_wr_d;
    reg [16:0] pack_waddr;
    reg [7:0] pack_wdata;
    initial pack_size = 0;
    always @(posedge clk) begin
        old_load <= load_pack;
        pack_wr_d <= pack_wr;
        if (pack_wr) begin
            pack_waddr <= pack_size;
            pack_wdata <= dl_data;
            pack_size <= pack_size + 1;
        end
    end

    wire mem_rd, mem_wr, pack_rd, tape_rd, tape_valid, tape_wr, kb_scan, tape_poll;
    wire [15:0] cpu_addr, pack_addr;
    wire [7:0] mem_din, mem_dout, pack_q, tape_q, tape_din, kb_keys;
    wire [22:0] tape_addr, tape_waddr;
    wire [3:0] kb_column;
    wire [7:0] ml, mr;
    reg [7:0] ce_cnt = 0;
    reg ce_8m;
    always @(posedge clk) begin
        ce_8m <= ce_cnt + 8'd28 >= 8'd129;
        ce_cnt <= ce_cnt + 8'd28 >= 8'd129 ? ce_cnt + 8'd28 - 8'd129 : ce_cnt + 8'd28;
    end

    memory memory(
        .clk(clk),
        .reset(reset & ~load_pack & ~load_tape),
        .cpu_rd(mem_rd),
        .cpu_wr(mem_wr),
        .cpu_addr(cpu_addr),
        .cpu_din(mem_din),
        .cpu_dout(mem_dout),
        .rom_rd(pack_rd),
        .rom_addr(pack_addr),
        .rom_dout(pack_q),
        .tape_rd(tape_rd),
        .tape_addr(tape_addr),
        .tape_dout(tape_q),
        .tape_valid(tape_valid),
        .load_wr(tape_wr | pack_wr_d),
        .load_addr(pack_wr_d ? {6'd0, 17'h10000 + pack_waddr} : tape_waddr),
        .load_din(pack_wr_d ? pack_wdata : tape_din),
        .sdram_addr(sdram_addr),
        .sdram_din(sdram_din),
        .sdram_dout(mem_q),
        .sdram_rd(sdram_rd),
        .sdram_we(sdram_we),
        .sdram_ready(mem_cnt == 0)
    );

    machine machine(
        .clk(clk),
        .ce_8m(ce_8m),
        .reset(reset),
        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .addr(cpu_addr),
        .mem_din(mem_din),
        .mem_dout(mem_dout),
        .pack_rd(pack_rd),
        .pack_addr(pack_addr),
        .pack_dout({1'b0, pack_addr} < pack_size ? pack_q : 8'hff),
        .kb_column(kb_column),
        .kb_scan(kb_scan),
        .kb_keys(kb_keys),
        .tape_in(line_on ? line_in : tape_level),
        .tape_poll(tape_poll),
        .tape_out(tape_out),
        .joy_k3(1'b0),
        .joy_k4(1'b0),
        .joy_a(5'd0),
        .joy_b(5'd0),
        .mouse_on(1'b0),
        .mouse_strobe(1'b0),
        .mouse_x(9'd0),
        .mouse_y(9'd0),
        .mouse_buttons(2'd0),
        .mif85_on(mif85_on),
        .beeper(beeper),
        .mif85_l(ml),
        .mif85_r(mr),
        .red_led(),
        .color_mode(color_mode),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .r(r),
        .g(g),
        .b(b)
    );

    keyboard keyboard(
        .clk(clk),
        .reset(reset),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .column(kb_column),
        .keys(kb_keys)
    );

    tape tape(
        .clk(clk),
        .reset(reset),
        .download(load_tape),
        .wr(dl_wr),
        .din(dl_data),
        .rewind(1'b0),
        .always_on(1'b0),
        .poll(tape_poll),
        .keyboard(kb_scan),
        .load_wr(tape_wr),
        .load_addr(tape_waddr),
        .load_din(tape_din),
        .mem_rd(tape_rd),
        .mem_addr(tape_addr),
        .mem_dout(tape_q),
        .mem_valid(tape_valid),
        .playing(playing),
        .level(tape_level)
    );

    // the CPU takes a byte before its read is done
    reg pend;
    reg old_dbin;
    always @(posedge clk) begin
        old_dbin <= machine.dbin;
        if (mem_rd) pend <= 1'b1;
        else if (memory.owner == 0 & memory.busy == 5 & sdram_rd) pend <= 1'b0;
    end
    assign late = old_dbin & ~machine.dbin & pend & machine.status[7];

    reg old_s;
    always @(posedge clk) old_s <= machine.dbin;
    assign fetch = machine.dbin & ~old_s & machine.status[5];
    assign addr = cpu_addr;
    assign mif85 = ml;

endmodule
