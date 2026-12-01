// Regression test for the 8035 reset polarity used by the boot ROM.
//
// t48_core.reset_i is active low (t48_pack.vhd: res_active_c = 0). Control bit 4
// is /IO RES: 1 runs the aux CPU, 0 holds it in reset. A previous polarity guard
// could flip this and hang the boot ROM's OUT F8=19h/1Ah status2 handshake.
module tb_aux_reset;
  reg clk = 0;
  reg reset = 1;
  reg [7:0] ctrl = 8'h10;

  wire [3:0] kbd_col;
  wire [7:0] status2;
  wire mark, motors_on, kb_int, alive;

  aux_8035 dut (
    .clk(clk), .reset(reset), .ctrl(ctrl),
    .rom_wr(1'b0), .rom_waddr(11'd0), .rom_wdata(8'd0),
    .hole(1'b0), .rows_n(8'hFF),
    .kbd_col(kbd_col), .status2(status2), .mark(mark),
    .motors_on(motors_on), .kb_int(kb_int), .alive(alive)
  );

  always #1 clk = ~clk;

  integer errors = 0;

  task check(input expected, input [255:0] msg);
    if (dut.core_reset !== expected) begin
      $display("FAIL: %0s: core_reset=%0b expected=%0b", msg, dut.core_reset, expected);
      errors = errors + 1;
    end
  endtask

  initial begin
    // System reset always holds the core in reset, regardless of ctrl.
    reset = 1; ctrl = 8'h10;
    #2; check(1'b0, "system reset");

    // After reset, ctrl bit4=1 runs the aux CPU.
    reset = 0; ctrl = 8'h10;
    #2; check(1'b1, "ctrl bit4 set");

    // Keyboard-enable command OUT F8=03h clears bit4 and holds it in reset.
    ctrl = 8'h03;
    #2; check(1'b0, "keyboard enable command");

    // The key-read and motor-start commands set bit4 and run it.
    ctrl = 8'h19;
    #2; check(1'b1, "key low nibble command");
    ctrl = 8'h1A;
    #2; check(1'b1, "key high nibble command");
    ctrl = 8'h1D;
    #2; check(1'b1, "motor start command");

    if (errors != 0) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end
endmodule
