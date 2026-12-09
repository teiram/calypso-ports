// Simulation-only models for Verilator: the VDAC palette RAM (an altsyncram in the
// core), the "no ROM" overlay (VHDL that GHDL cannot convert; passes black through) and
// the CYC1000 SDRAM chip (W9864G6: 4 banks x 4096 rows x 256 columns x 16 bits).

module VDAC (
    input [15:0] data,
    input [7:0] rdaddress,
    input rdclock,
    input [7:0] wraddress,
    input wrclock,
    input wren,
    output reg [15:0] q
);
    reg [15:0] mem[0:255];
    initial $readmemh("VDAC.hex", mem);
    always @(posedge wrclock) if (wren) mem[wraddress] <= data;
    always @(posedge rdclock) q <= mem[rdaddress];
endmodule

module ovo #(parameter COLS = 32, LINES = 2, RGB = 24'hFFFFFF, H_OFFSET = 4, V_OFFSET = 45) (
    input [7:0] i_r, i_g, i_b,
    input i_clk,
    input [10:0] i_Hcount,
    input [9:0] i_VCount,
    output [7:0] o_r, o_g, o_b,
    input ena,
    input [COLS*5-1:0] in0,
    input [COLS*5-1:0] in1
);
    assign o_r = i_r;
    assign o_g = i_g;
    assign o_b = i_b;
endmodule

// CAS latency 3, burst 2 sequential reads (auto precharge), single writes with DQM.
// Read data is driven from the third SDRAM_CLK edge after READ to the fourth (word 0),
// then the fourth to the fifth (word 1): the controller samples word 0 at the fourth
// CLK_114 edge after READ, as on the board (a cycle later it gets word 1).
module sdr_model (
    input clk,
    input [12:0] A,
    input [1:0] BA,
    inout [15:0] DQ,
    input DQML, DQMH,
    input nWE, nCAS, nRAS, nCS, CKE
);
    reg [15:0] mem[0:4*4096*256-1];
    reg [11:0] row[0:3];
    reg [21:0] rd_addr[1:5];
    reg [5:1] rd_v = 0;
    reg [15:0] dq_out;
    reg dq_oe = 0;
    assign DQ = dq_oe ? dq_out : 16'hzzzz;

    wire [2:0] cmd = {nRAS, nCAS, nWE};
    wire [21:0] col_addr = {BA, row[BA], A[7:0]};

    always @(posedge clk) begin
        rd_v <= {rd_v[4:1], 1'b0};
        for (int i = 5; i > 1; i--) rd_addr[i] <= rd_addr[i-1];
        if (!nCS) begin
            case (cmd)
            3'b011: row[BA] <= A[11:0];                         // ACTIVE
            3'b101: begin rd_v[1] <= 1'b1; rd_addr[1] <= col_addr; end  // READ
            3'b100: begin                                       // WRITE
                if (!DQML) mem[col_addr][7:0] <= DQ[7:0];
                if (!DQMH) mem[col_addr][15:8] <= DQ[15:8];
            end
            default: ;
            endcase
        end
        dq_oe <= 1'b0;
        // rd_v[k] is seen on the k-th edge after READ: drive word 0 from edge 3, word 1 from edge 4
        if (rd_v[3]) begin dq_oe <= 1'b1; dq_out <= mem[rd_addr[3]]; end
        if (rd_v[4]) begin dq_oe <= 1'b1; dq_out <= mem[{rd_addr[4][21:1], ~rd_addr[4][0]}]; end
    end
endmodule
