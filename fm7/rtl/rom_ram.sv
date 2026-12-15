// System ROM in block RAM: read port for the CPU, write port for the ROM loader.

module rom_ram #(
    parameter AW = 11
) (
    input clk,
    input [AW-1:0] addr,
    output reg [7:0] q,
    input we,
    input [AW-1:0] waddr,
    input [7:0] wdata
);

    (* ramstyle = "no_rw_check" *) reg [7:0] mem [0:(1<<AW)-1];

    always @(posedge clk) begin
        if (we)
            mem[waddr] <= wdata;
        q <= mem[addr];
    end

endmodule
