`default_nettype wire
`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: N/A
// Engineer: AlexTheCat123
// 
// Create Date: 09/23/2025 05:41:58 PM
// Design Name: Apple Lisa Floppy Controller RAM (444C-3)
// Module Name: IO_RAM_444C_3
// Project Name: LisaFPGA
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module IO_RAM_444C_3(
    input logic clk,
    input logic [9:0] A,
    input logic spoof_88,
    input logic _CS,
    input logic R_W,
    input logic [3:0] D_in,
    output wire [3:0] D_out,
    input  logic [9:0] dbg_A,
    output logic [3:0] dbg_D
    );

    // Calypso: clocked by clk on the falling edge of _CS (instead of by _CS itself),
    // with a synchronous read and no debug read port, so the RAM goes into M9K.
    logic [3:0] RAM_array [0:1023];

    assign dbg_D = 4'h0;

    logic [3:0] D_out_int;
    logic [3:0] D_q;
    logic read_88;
    logic old_cs = 1'b1;

    assign D_out = (!_CS && R_W) ? (read_88 ? 4'h8 : D_q) : 4'bz;

    always_ff @(posedge clk) begin
        old_cs <= _CS;
        D_q <= RAM_array[A];
        if (old_cs && !_CS) begin
            if (R_W) begin
                read_88 <= A == 10'h018 && spoof_88;
            end else begin
                RAM_array[A] <= D_in;
                read_88 <= 1'b0;
            end
        end
    end

endmodule
