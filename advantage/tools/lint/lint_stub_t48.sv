// lint stub for common/t48/rtl/vhdl/t48_core.vhd (entity t48_core)
module t48_core #(
  parameter xtal_div_3_g        = 1,
  parameter register_mnemonic_g = 1,
  parameter include_port1_g     = 1,
  parameter include_port2_g     = 1,
  parameter include_bus_g       = 1,
  parameter include_timer_g     = 1,
  parameter sample_t1_state_g   = 4
) (
  input  wire       xtal_i,
  input  wire       xtal_en_i,
  input  wire       reset_i,
  input  wire       t0_i,
  output wire       t0_o,
  output wire       t0_dir_o,
  input  wire       int_n_i,
  input  wire       ea_i,
  output wire       rd_n_o,
  output wire       psen_n_o,
  output wire       wr_n_o,
  output wire       ale_o,
  input  wire [7:0] db_i,
  output wire [7:0] db_o,
  output wire       db_dir_o,
  input  wire       t1_i,
  input  wire [7:0] p2_i,
  output wire [7:0] p2_o,
  output wire       p2l_low_imp_o,
  output wire       p2h_low_imp_o,
  input  wire [7:0] p1_i,
  output wire [7:0] p1_o,
  output wire       p1_low_imp_o,
  output wire       prog_n_o,
  input  wire       clk_i,
  input  wire       en_clk_i,
  output wire       xtal3_o,
  output wire [7:0] dmem_addr_o,
  output wire       dmem_we_o,
  input  wire [7:0] dmem_data_i,
  output wire [7:0] dmem_data_o,
  output wire [11:0] pmem_addr_o,
  input  wire [7:0] pmem_data_i
);
  assign {t0_o, t0_dir_o, rd_n_o, psen_n_o, wr_n_o, ale_o, db_dir_o} = 7'h7F;
  assign db_o = 8'h00;
  assign {p2l_low_imp_o, p2h_low_imp_o, p1_low_imp_o, prog_n_o} = 4'hF;
  assign p1_o = 8'hFF;
  assign xtal3_o = 1'b0;
  assign dmem_addr_o = 8'h00;
  assign dmem_we_o = 1'b0;
  assign dmem_data_o = 8'h00;
  assign pmem_addr_o = 12'h000;
endmodule
