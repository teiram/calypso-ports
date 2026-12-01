// Regression test for the arm-to-sync contract on port 80h.
//
// A read flag set after this slot's field has ended must not let IN 80 consume
// stale bytes from the middle of the slot. data_ready must stay low until the
// separator latches the next slot's FBh: a read armed after FBh is always
// served by the next slot's sync (tb_floppy_ctrl_field_phase covers the phase
// margins and the sticky late_arm flag).
`timescale 1ns/1ps

module tb_floppy_ctrl_sync_gate;
  localparam CLK_HZ = 480000;   // 15 clk/byte, 9600 clk/slot

  reg clk = 0;
  reg reset = 1;
  reg motors_on = 0;
  reg dc_wr = 0;
  reg [7:0] dc_din = 8'h00;
  reg rdflag_set = 0;
  reg rdflag_clr = 0;
  reg sync_taken = 0;
  reg data_taken = 0;
  reg buf_ok = 1;

  wire sync_ready, data_ready, data_from_buf;
  wire [7:0] data_const;
  wire [9:0] rd_ptr;
  wire [6:0] ltrk;
  wire [3:0] rd_sec;
  wire sel_mounted, hole, serial_data, wp, track0;
  // internals the checks need
  wire [9:0] pos = dut.pos;
  wire [3:0] sec = dut.sec_idx;
  wire rd_flag = dut.rd_flag;
  wire slot_wrap = dut.slot_cnt == dut.SLOT_CLKS-1;

  floppy_ctrl #(
      .CLK_HZ(CLK_HZ))
  dut(
      .clk(clk),
      .reset(reset),

      .dc_wr(dc_wr),
      .dc_din(dc_din),
      .rdflag_set(rdflag_set),
      .rdflag_clr(rdflag_clr),

      .wrflag_set(1'b0),
      .wr_taken(1'b0),
      .wr_val(8'h00),
      .wr_ready(),
      .wr_en(),
      .wr_sec(),
      .wr_off(),
      .wr_data(),
      .wr_drv(),
      .wr_commit(),
      .wr_commit_sec(),
      .wr_commit_drv(),

      .motors_on(motors_on),
      .mounted(2'b01),
      .two_sided(2'b00),

      .hole(hole),
      .serial_data(serial_data),
      .wp(wp),
      .track0(track0),

      .sync_taken(sync_taken),
      .sync_ready(sync_ready),
      .data_taken(data_taken),
      .data_val(8'h00),
      .buf_ok(buf_ok),
      .rd_sec(rd_sec),
      .data_ready(data_ready),
      .data_from_buf(data_from_buf),
      .data_const(data_const),

      .drv(),
      .ltrk0(ltrk),
      .ltrk1(),
      .rd_ptr(rd_ptr),
      .sel_mounted(sel_mounted)
  );

  always #1 clk = ~clk;

  integer errors = 0;

  task automatic check(input cond, input [255:0] msg);
    if (!cond) begin
      $display("FAIL: %0s (pos=%0d rd_ptr=%0d sync=%0b data=%0b)",
               msg, pos, rd_ptr, sync_ready, data_ready);
      errors = errors + 1;
    end
  endtask

  initial begin
    repeat (4) @(posedge clk);
    reset <= 0;
    motors_on <= 1;
    @(posedge clk);
    dc_wr <= 1;
    dc_din <= 8'h01;              // select drive 0
    @(posedge clk);
    dc_wr <= 0;

    // Arm after this slot's field (FBh through CRC) has already gone past.
    // There is no replay: the sequence waits for the next slot's sync.
    wait (pos > 10'd600);
    @(posedge clk);
    rdflag_set <= 1;
    @(posedge clk);
    rdflag_set <= 0;

    // No data and no stale sync until the following slot.
    repeat (4) @(posedge clk);
    check(!data_ready, "late arm must not serve data before next sync");
    check(!sync_ready, "late arm must not serve stale sync");

    // At the next FB the separator arms; the address byte follows one byte later.
    wait (pos < 10'd5);
    wait (pos == 10'd33);
    repeat (20) @(posedge clk);   // one byte period is 15 clocks at CLK_HZ=480000
    check(sync_ready, "next slot sync must be ready");
    check(data_ready, "address byte must be ready after the new sync");
    check(rd_ptr == 10'd34, "rd_ptr must still be at the address byte");

    if (errors != 0) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end
endmodule
