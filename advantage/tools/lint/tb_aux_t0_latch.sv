// Regression test for the 8035 T0 sector-pulse latch (rtl/aux_8035.sv).
//
// T0 must be set by the leading edge of the hole and cleared by the firmware's
// P2.2 strobe, and must NOT re-assert while the same hole is still present.
// With a raw hole on T0, a lost R6.5 "hole seen" bit (main-loop RMW race at
// 13Ch) made the next ISR tick decode the same hole as the index hole, which
// desynchronised the 8035 sector count from floppy_ctrl (LED6 / T4 errors).
//
// iverilog -g2012 -o tb.out rtl/aux_8035.sv tools/lint/lint_stub_t48.sv \
//          tools/lint/tb_aux_t0_latch.sv && vvp tb.out
module tb_aux_t0_latch;
  reg clk = 0, reset = 1, hole = 0;
  reg [7:0] ctrl = 8'h10;
  wire [3:0] kbd_col; wire [7:0] status2; wire mark, motors_on, kb_int, alive;

  aux_8035 dut (
    .clk(clk), .reset(reset), .ctrl(ctrl),
    .rom_wr(1'b0), .rom_waddr(11'd0), .rom_wdata(8'd0),
    .hole(hole), .rows_n(8'hFF), .kbd_col(kbd_col),
    .status2(status2), .mark(mark),
    .motors_on(motors_on), .kb_int(kb_int), .alive(alive)
  );

  always #1 clk = ~clk;

  integer errors = 0;
  task check(input expected, input [255:0] msg);
    if (dut.t0_q !== expected) begin
      $display("FAIL: %0s: t0=%0b expected=%0b", msg, dut.t0_q, expected);
      errors = errors + 1;
    end
  endtask

  // one P2.2 low pulse, as issued by the ISR at 290h (ANL P2,#FB / ORL P2,#04)
  task p22_strobe;
    begin
      force dut.p2_o = 8'hFB; repeat (4) @(posedge clk);
      force dut.p2_o = 8'hFF; repeat (4) @(posedge clk);
    end
  endtask

  initial begin
    force dut.p2_o = 8'hFF;
    repeat (4) @(posedge clk);
    reset = 0;
    repeat (4) @(posedge clk);
    check(1'b0, "idle, no hole");

    hole = 1; repeat (2) @(posedge clk); #0.1;
    check(1'b1, "hole leading edge sets T0");

    repeat (20) @(posedge clk);
    check(1'b1, "T0 held until the 8035 acknowledges");

    p22_strobe; #0.1;
    check(1'b0, "P2.2 strobe clears T0");

    repeat (20) @(posedge clk); #0.1;
    check(1'b0, "same hole still present: no second pulse");

    p22_strobe; #0.1;
    check(1'b0, "extra P2.2 strobe while hole high");

    hole = 0; repeat (4) @(posedge clk); #0.1;
    check(1'b0, "end of hole");

    hole = 1; repeat (2) @(posedge clk); #0.1;
    check(1'b1, "next hole sets T0 again");

    ctrl = 8'h03; repeat (2) @(posedge clk); #0.1;
    check(1'b0, "8035 held in reset clears T0");

    if (errors != 0) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end
endmodule
