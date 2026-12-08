// Keyboard: the 8041A (8278 firmware) on the T48 UPI-41 core, at 6 MHz as the board's crystal,
// scanning the PS/2 key matrix. P1 bits 6-3 select the column, bits 2-0 the row; on the rising
// edge of P1 bit 7 the key state is latched into T0 (1 = down). P2 is only read back.
// Host side at ports 10h (data) / 11h (command, status).

module keyboard #(
    parameter CLK_HZ = 48_000_000
) (
    input clk,
    input reset,

    // 8041 ROM download (1 KB)
    input rom_wr,
    input [9:0] rom_addr,
    input [7:0] rom_din,

    input cs,
    input a0,
    input rd,
    input wr,
    input [7:0] din,
    output [7:0] dout,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code
);

    localparam XTAL_DIV = CLK_HZ / 6_000_000;

    reg [3:0] xtal_cnt;
    wire xtal_en = (xtal_cnt == XTAL_DIV - 1);

    always @(posedge clk) begin
        xtal_cnt <= xtal_en ? 4'd0 : xtal_cnt + 4'd1;
    end

    wire [7:0] p1;
    wire [7:0] p2;
    wire xtal3;
    wire [7:0] dmem_addr;
    wire dmem_we;
    wire [7:0] dmem_dout;
    reg [7:0] dmem_q;
    wire [10:0] pmem_addr;
    reg [7:0] pmem_q;
    reg t0;

    // generics at their defaults: XTAL / 3, UPI-41A, T1 sampled in state 4
    upi41_core upi41_core(
        .xtal_i(clk),
        .xtal_en_i(xtal_en),
        .reset_i(~reset),
        .t0_i(t0),
        .cs_n_i(~cs),
        .rd_n_i(~rd),
        .a0_i(a0),
        .wr_n_i(~wr),
        .sync_o(),
        .db_i(din),
        .db_o(dout),
        .db_dir_o(),
        .t1_i(1'b0),
        .p2_i(p2),
        .p2_o(p2),
        .p2l_low_imp_o(),
        .p2h_low_imp_o(),
        .p1_i(p1),
        .p1_o(p1),
        .p1_low_imp_o(),
        .prog_n_o(),

        .clk_i(clk),
        .en_clk_i(xtal3),
        .xtal3_o(xtal3),
        .dmem_addr_o(dmem_addr),
        .dmem_we_o(dmem_we),
        .dmem_data_i(dmem_q),
        .dmem_data_o(dmem_dout),
        .pmem_addr_o(pmem_addr),
        .pmem_data_i(pmem_q)
    );

    reg [7:0] prom[0:1023];

    always @(posedge clk) begin
        if (rom_wr) prom[rom_addr] <= rom_din;
        pmem_q <= prom[pmem_addr[9:0]];
    end

    reg [7:0] dmem[0:63];

    always @(posedge clk) begin
        if (dmem_we) dmem[dmem_addr[5:0]] <= dmem_dout;
        dmem_q <= dmem[dmem_addr[5:0]];
    end

    wire key_down;

    kbd_matrix kbd_matrix(
        .clk(clk),
        .reset(reset),

        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),

        .col_sel(p1[6:3]),
        .row_sel(p1[2:0]),
        .key_down(key_down)
    );

    reg old_strobe;

    always @(posedge clk) begin
        old_strobe <= p1[7];
        if (reset)
            t0 <= 1'b1;
        else if (~old_strobe & p1[7])
            t0 <= key_down;
    end

endmodule
