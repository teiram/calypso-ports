`timescale 1ps/1ps
module tb_pll;
reg clk12 = 0; always #41667 clk12 = ~clk12;
wire [4:0] clkv;
wire areset, sena, sdata, sdout, cupd, sdone, pstep, pdone, locked;
wire [2:0] psel; wire pud;
MF_cycloneiii_pll #(
 .inclk0_input_frequency(83333), .operation_mode("normal"), .compensate_clock("clk0"), .pll_type("auto"),
 .clk0_multiply_by(9), .clk0_divide_by(1), .clk1_multiply_by(9), .clk1_divide_by(1),
 .m(108), .n(1), .m_initial(1), .vco_post_scale(1),
 .c0_high(6), .c0_low(6), .c0_initial(1), .c0_mode("even"), .c0_ph(0),
 .c1_high(6), .c1_low(6), .c1_initial(1), .c1_mode("even"), .c1_ph(0),
 .c2_high(6), .c2_low(6), .c2_initial(3), .c2_mode("even"), .c2_ph(0), .clk2_multiply_by(9), .clk2_divide_by(1),
 .clk0_counter("c0"), .clk1_counter("c1"), .clk2_counter("c2"),
 .charge_pump_current(1), .loop_filter_r(" 1.000000"), .loop_filter_c(0),
 .vco_phase_shift_step(96), .scan_chain_mif_file(""), .simulation_type("functional")
) pll (.inclk({1'b0, clk12}), .fbin(1'b0), .clkswitch(1'b0), .pfdena(1'b1), .areset(areset), .clk(clkv), .locked(locked),
 .scanclk(clk12), .scanclkena(sena), .scandata(sdata), .scandataout(sdout), .scandone(sdone), .configupdate(cupd),
 .phasecounterselect(psel), .phasestep(pstep), .phaseupdown(pud), .phasedone(pdone));

reg [4:0] k = 12; reg [6:0] m = 108; reg cfg_req = 0, step_req = 0; reg signed [2:0] duty = 0;
wire cfg_ack, step_ack, cfg_err;
pll_ctrl ctl(.clk(clk12), .m(m), .k(k), .duty(duty), .cfg_req(cfg_req), .cfg_ack(cfg_ack), .cfg_err(cfg_err),
 .step_req(step_req), .step_ack(step_ack), .pll_areset(areset), .scanclkena(sena), .scandata(sdata),
 .scandataout(sdout), .configupdate(cupd), .scandone(sdone), .phasecounterselect(psel), .phaseupdown(pud),
 .phasestep(pstep), .phasedone(pdone), .locked(locked));

// measure periods of c0, c1 and c1 - c0 offset
realtime t0, t0p, t1; real per0, off;
always @(posedge clkv[0]) begin per0 = $realtime - t0; t0p = t0; t0 = $realtime; end
always @(posedge clkv[1]) begin t1 = $realtime; off = t1 - t0; end
realtime t2r; real hi2, off2;
always @(posedge clkv[2]) begin t2r = $realtime; off2 = t2r - t0; end
always @(negedge clkv[2]) hi2 = $realtime - t2r;

integer i; reg [143:0] model;
initial begin
  wait(locked); #2000000;
  for (i = 0; i < 144; i = i + 1) model[i] = pll.scan_data[142 - i];
  $display("model M field ok? %b", model);
  $display("c0 period %0.1f ps, c1-c0 %0.1f", per0, off);
  k = 9; cfg_req = 1; wait(cfg_ack == 1); 
  $display("read chain %b err=%b", ctl.chain, cfg_err);
  wait(locked); #2000000;
  $display("k=9: c0 period %0.1f ps, c1-c0 %0.1f, err=%b", per0, off, cfg_err);
  for (i = 0; i < 10; i = i + 1) begin step_req = ~step_req; wait(step_ack == step_req); end
  #1000000; $display("10 steps: c1-c0 %0.1f", off);
  k = 15; duty = -2; cfg_req = 0; wait(cfg_ack == 0); wait(locked); #2000000;
  $display("k=15: c0 period %0.1f ps, c1-c0 %0.1f, err=%b, c2 high %0.1f c2-c0 %0.1f", per0, off, cfg_err, hi2, off2);
  k = 12; duty = 2; cfg_req = 1; wait(cfg_ack == 1); wait(locked); #2000000;
  $display("k=12 duty+2: c0 period %0.1f ps, c2 high %0.1f c2-c0 %0.1f", per0, hi2, off2);
  m = 100; k = 9; duty = 0; cfg_req = 0; wait(cfg_ack == 0); wait(locked); #2000000;
  $display("m=100 k=9 (133.3): c0 period %0.1f ps, c2 high %0.1f c2-c0 %0.1f err=%b", per0, hi2, off2, cfg_err);
  for (i = 0; i < 8; i = i + 1) begin step_req = ~step_req; wait(step_ack == step_req); end
  #1000000; $display("8 steps at 1200: c1-c0 %0.1f", off);
  m = 96; k = 12; cfg_req = 1; wait(cfg_ack == 1); wait(locked); #2000000;
  $display("m=96 k=12 (96): c0 period %0.1f ps err=%b", per0, cfg_err);
  m = 108; k = 12; cfg_req = 0; wait(cfg_ack == 0); wait(locked); #2000000;
  $display("m=108 k=12 (108): c0 period %0.1f ps err=%b", per0, cfg_err);
  $finish;
end
initial #2000000000 begin $display("timeout"); $finish; end
endmodule
