// The computer and the SDRAM controller, with a model of the chip

module tb(
    input clk,
    input clk_sdram, // twice clk
    input clk_vid,
    input reset,
    input hasci,
    input fast_disk,
    input has_multifont,
    input load_wr,
    input [16:0] load_addr,
    input [7:0] load_din,
    input persistence,
    input [63:0] host_time,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [1:0] img_mounted,
    input [31:0] img_bytes,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output hs,
    output vs,
    output hb,
    output vb,
    output [3:0] level,
    output sound,
    output motor,
    output fetch,
    output [15:0] addr,
    output io_wr,
    output io_rd,
    output [7:0] io_addr,
    output [7:0] io_data,
    output irq,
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

    wire mem_rd, mem_wr, vid_rd, vid_valid, gdc_rd, gdc_wr, gdc_done;
    wire multifont_rd;
    wire [22:0] multifont_addr;
    wire [7:0] multifont_dout;
    wire glow_rd, glow_valid, glow_wr, glow_done;
    wire [22:4] glow_raddr;
    wire [22:3] glow_waddr;
    wire [63:0] glow_din;
    wire [22:0] mem_addr;
    wire [7:0] mem_din, mem_dout;
    wire [22:4] vid_addr;
    wire [127:0] vid_dout;
    wire [22:1] gdc_addr;
    wire [15:0] gdc_din, gdc_dout;

    memory memory(
        .clk(clk_sdram),
        .clk_sys(clk),
        .reset(1'b0),
        .cpu_rd(mem_rd),
        .cpu_wr(mem_wr),
        .cpu_addr(mem_addr),
        .cpu_din(mem_din),
        .cpu_dout(mem_dout),
        .graph_rd(vid_rd),
        .graph_addr(vid_addr),
        .graph_dout(vid_dout),
        .graph_valid(vid_valid),
        .glow_rd(glow_rd),
        .glow_raddr(glow_raddr),
        .glow_valid(glow_valid),
        .glow_wr(glow_wr),
        .glow_waddr(glow_waddr),
        .glow_din(glow_din),
        .glow_done(glow_done),
        .font_rd(multifont_rd),
        .font_addr(multifont_addr),
        .font_dout(multifont_dout),
        .load_wr(load_wr),
        .load_addr({6'b001010, load_addr}),
        .load_din(load_din),
        .gdc_rd(gdc_rd),
        .gdc_wr(gdc_wr),
        .gdc_addr(gdc_addr),
        .gdc_din(gdc_din),
        .gdc_dout(gdc_dout),
        .gdc_done(gdc_done),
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
        .dip(8'he1),
        .key_leds(),
        .font_wr(1'b0),
        .font_addr(12'd0),
        .font_din(8'd0),
        .img_size(img_bytes),
        .*
    );

    // the CPU takes a byte before its read is done
    assign late = machine.rd_end & machine.ram_sel & (memory.want[0] | (memory.busy & memory.op == 0));
    assign fetch = ~machine.m1_n & machine.old_m1_n;
    assign addr = machine.cpu_addr;
    assign io_wr = machine.io_wr_stb;
    assign io_rd = machine.io_rd_end;
    assign io_addr = machine.io_addr;
    assign io_data = machine.io_wr_stb ? machine.dout : machine.io_din;
    assign irq = machine.ack;

endmodule
