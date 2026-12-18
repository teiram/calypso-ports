// Q10MF, the MultiFont card: an 8039 with its program, that reads 6 ROMs of 16 KB with the
// characters. They are in the SDRAM.

module multifont(
    input clk, // 32 MHz
    input reset,

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input a0, // status
    input [7:0] din,
    output [7:0] dout,
    output reg irq,

    output reg font_rd,
    output reg [16:0] font_addr,
    input [7:0] font_dout
);

    reg [7:0] to_card;
    reg [7:0] to_host;
    reg obf; // the card has not read the byte
    reg ibf; // the computer has not read the byte
    wire error;

    assign dout = a0 ? {ibf, 5'd0, error, obf} : to_host;

    /////////////////  8039  /////////////////

    reg [5:0] ce_acc;
    reg ce; // 9 MHz = 32 * 9 / 32

    always @(posedge clk) begin
        ce <= ce_acc >= 6'd23;
        ce_acc <= ce_acc >= 6'd23 ? ce_acc - 6'd23 : ce_acc + 6'd9;
        if (reset)
            ce_acc <= 6'd0;
    end

    reg [7:0] rom[2048];
    reg [7:0] rom_q;
    reg [7:0] ram[128];
    reg [7:0] ram_q;
    wire [11:0] rom_addr;
    wire [7:0] ram_addr;
    wire [7:0] ram_din;
    wire ram_we;
    wire [7:0] p1;
    wire [7:0] p2;
    wire [7:0] bus_out;
    wire rd_n;
    wire wr_n;
    wire prog_n;
    wire xtal3;

    initial $readmemh("rom/multifont.hex", rom);

    always @(posedge clk) begin
        rom_q <= rom[rom_addr[10:0]];
        if (ram_we)
            ram[ram_addr[6:0]] <= ram_din;
        ram_q <= ram[ram_addr[6:0]];
    end

    wire [7:0] bus_in = p1[0] ? to_card : p1[1] ? (font_addr[16:15] == 2'b11 ? 8'hff : font_dout) : 8'hff;

    t48_core cpu(
        .xtal_i(clk),
        .xtal_en_i(ce),
        .reset_i(~reset),

        .t0_i(obf),
        .t0_o(),
        .t0_dir_o(),
        .int_n_i(1'b1),
        .ea_i(1'b0),
        .t1_i(ibf),

        .rd_n_o(rd_n),
        .psen_n_o(),
        .wr_n_o(wr_n),
        .ale_o(),
        .prog_n_o(prog_n),

        .db_i(bus_in),
        .db_o(bus_out),
        .db_dir_o(),

        .p2_i(p2),
        .p2_o(p2),
        .p2l_low_imp_o(),
        .p2h_low_imp_o(),
        .p1_i(p1),
        .p1_o(p1),
        .p1_low_imp_o(),

        .clk_i(clk),
        .en_clk_i(xtal3),
        .xtal3_o(xtal3),

        .dmem_addr_o(ram_addr),
        .dmem_we_o(ram_we),
        .dmem_data_i(ram_q),
        .dmem_data_o(ram_din),

        .pmem_addr_o(rom_addr),
        .pmem_data_i(rom_q)
    );

    assign error = p2[5];

    /////////////////  ADDRESS LATCH  /////////////////

    // the 8243 takes the operation and the port when PROG falls, and the data when it rises
    reg old_prog_n;
    reg [3:0] operation;
    reg [15:0] latch;
    wire [3:0] nibble = latch[{operation[1:0], 2'b00} +: 4];
    wire [16:0] address = {p2[7], latch};

    always @(posedge clk) begin
        old_prog_n <= prog_n;
        if (~prog_n & old_prog_n)
            operation <= p2[3:0];
        if (prog_n & ~old_prog_n) begin
            case (operation[3:2])
                2'b01: latch[{operation[1:0], 2'b00} +: 4] <= p2[3:0];
                2'b10: latch[{operation[1:0], 2'b00} +: 4] <= nibble | p2[3:0];
                2'b11: latch[{operation[1:0], 2'b00} +: 4] <= nibble & p2[3:0];
                default: ;
            endcase
        end

        font_rd <= address != font_addr;
        font_addr <= address;
        if (reset) begin
            latch <= 16'd0;
            operation <= 4'd0;
            old_prog_n <= 1'b1;
        end
    end

    /////////////////  HANDSHAKE  /////////////////

    reg old_rd_n;
    reg old_wr_n;

    always @(posedge clk) begin
        old_rd_n <= rd_n;
        old_wr_n <= wr_n;

        if (rd_n & ~old_rd_n & p1[0])
            obf <= 1'b0;
        if (wr_n & ~old_wr_n) begin
            to_host <= bus_out;
            ibf <= 1'b1;
        end else if (cs & rd & ~a0) begin
            ibf <= 1'b0;
        end

        if (cs & wr & ~a0) begin
            to_card <= din;
            obf <= 1'b1;
        end
        // a write in the status asks for an interrupt, to find the slot of the card
        if (~p1[7] | (cs & wr & a0))
            irq <= 1'b1;
        else if (cs & rd & a0)
            irq <= 1'b0;

        if (reset) begin
            {obf, ibf, irq} <= 3'd0;
            {to_card, to_host} <= 16'd0;
            {old_rd_n, old_wr_n} <= 2'b11;
        end
    end

endmodule
