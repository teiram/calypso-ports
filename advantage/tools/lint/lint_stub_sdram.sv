// lint stub for rtl/sdram.sv (inout reg SDRAM_DQ not verilator-lintable; file unchanged by the migration)
module sdram #(
  parameter CLK_HZ = 100_000_000
) (
  input  wire             init,
  input  wire             clk,
  inout  wire [15:0]      SDRAM_DQ,
  output wire [12:0]      SDRAM_A,
  output wire             SDRAM_DQML,
  output wire             SDRAM_DQMH,
  output wire [1:0]       SDRAM_BA,
  output wire             SDRAM_nCS,
  output wire             SDRAM_nWE,
  output wire             SDRAM_nRAS,
  output wire             SDRAM_nCAS,
  output wire             SDRAM_CKE,
  input  wire [1:0]       wtbt,
  input  wire [22:0]      addr,
  output wire [15:0]      dout,
  input  wire [15:0]      din,
  input  wire             we,
  input  wire             rd,
  output wire             ready
);
  assign SDRAM_A = 13'h0;
  assign {SDRAM_DQML, SDRAM_DQMH} = 2'b11;
  assign SDRAM_BA = 2'b00;
  assign {SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CKE} = 5'b11111;
  assign dout = 16'h0;
  assign ready = 1'b1;
endmodule
