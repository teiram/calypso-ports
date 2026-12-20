// Memories of VERA with byte enables, one block for each byte

module vera_byte_ram #(
    parameter INIT = ""
) (
    input wr_clk,
    input wr_en,
    input [7:0] wr_addr,
    input [7:0] wr_data,

    input rd_clk,
    input [7:0] rd_addr,
    output reg [7:0] rd_data
);

    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] mem[256];
    generate
        if (INIT != "") begin : has_init
            initial $readmemh(INIT, mem);
        end
    endgenerate

    always @(posedge wr_clk) if (wr_en) mem[wr_addr] <= wr_data;
    always @(posedge rd_clk) rd_data <= mem[rd_addr];

endmodule

module sprite_ram (
    input wr_clk_i,
    input rd_clk_i,
    input wr_clk_en_i,
    input rd_en_i,
    input rd_clk_en_i,
    input wr_en_i,
    input [3:0] ben_i,
    input [31:0] wr_data_i,
    input [7:0] wr_addr_i,
    input [7:0] rd_addr_i,
    output [31:0] rd_data_o
);

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : lane
            vera_byte_ram ram(
                .wr_clk(wr_clk_i),
                .wr_en(wr_en_i & ben_i[i]),
                .wr_addr(wr_addr_i),
                .wr_data(wr_data_i[i*8 +: 8]),

                .rd_clk(rd_clk_i),
                .rd_addr(rd_addr_i),
                .rd_data(rd_data_o[i*8 +: 8])
            );
        end
    endgenerate

endmodule

module palette_ram (
    input wr_clk_i,
    input rd_clk_i,
    input wr_clk_en_i,
    input rd_en_i,
    input rd_clk_en_i,
    input wr_en_i,
    input [1:0] ben_i,
    input [15:0] wr_data_i,
    input [7:0] wr_addr_i,
    input [7:0] rd_addr_i,
    output [15:0] rd_data_o
);

    genvar i;
    generate
        for (i = 0; i < 2; i = i + 1) begin : lane
            vera_byte_ram #(
                .INIT(i ? "rtl/palette_hi.hex" : "rtl/palette_lo.hex"))
            ram(
                .wr_clk(wr_clk_i),
                .wr_en(wr_en_i & ben_i[i]),
                .wr_addr(wr_addr_i),
                .wr_data(wr_data_i[i*8 +: 8]),

                .rd_clk(rd_clk_i),
                .rd_addr(rd_addr_i),
                .rd_data(rd_data_o[i*8 +: 8])
            );
        end
    endgenerate

endmodule
