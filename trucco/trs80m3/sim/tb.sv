// The machine with its ROM, 48K of RAM and the disk interface

module tb(
    input clk,
    input por,
    input reset,

    input [3:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [3:0] sd_rd,
    output [3:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output [7:0] kb_rows,
    input [7:0] kb_cols,

    output [15:0] cpu_a,
    output [7:0] cpu_do,
    output vram_we,
    output fdc_wr,
    output drv_wr,
    output wait_n,
    output drq,
    output fdc_rd,
    output [7:0] fdc_dout
);

    reg [7:0] ram[65536];
    reg [7:0] rom[16384];
    reg [7:0] ram_q;
    reg [7:0] rom_q;
    initial $readmemh("rom.hex", rom);

    wire [15:0] ram_addr;
    wire ram_rd;
    wire ram_wr;
    wire [13:0] rom_addr;

    always @(posedge clk) begin
        if (ram_wr)
            ram[ram_addr] <= cpu_do;
        ram_q <= ram[ram_addr];
        rom_q <= rom[rom_addr];
    end

    trs80 machine(
        .clock_i(clk),
        .por_i(por),
        .reset_i(reset),

        .ram_addr_o(ram_addr),
        .ram_data_in_o(cpu_do),
        .ram_data_out_i(ram_q),
        .ram_rd_o(ram_rd),
        .ram_wr_o(ram_wr),

        .rom_addr_o(rom_addr),
        .rom_data_out_i(rom_q),

        .cas500_i(1'b0),
        .cas1500_i(1'b0),

        .kb_rows_o(kb_rows),
        .kb_columns_i(kb_cols),

        .bus_int_n_i(1'b1),
        .bus_wait_n_i(1'b1),
        .bus_extiosel_n_i(1'b1),

        .img_mounted(img_mounted),
        .img_size(img_size),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_dout_strobe(sd_buff_wr),

        .D_cpu_a_o(cpu_a)
    );

    assign vram_we = machine.vram_we_s;
    assign drv_wr = machine.drv_sel_en_s;
    assign wait_n = machine.fdc_wait_n_s;
    assign drq = machine.disk_if.drq;
    assign fdc_wr = machine.diskout_en_s;
    assign fdc_rd = machine.diskin_en_s;
    assign fdc_dout = machine.fdc_data_out_s;

endmodule
