// Regression test: a sync byte is only valid when the sector field can be
// delivered. If IN 81 accepts FBh before the track BRAM is ready, IN 80 stalls
// inside the field and the read drifts out of the 20 ms slot, producing T4
// mark-window timeouts and failed LOAD SYSTEM attempts. The CPU must instead
// wait for a later FBh whose field is ready, which is the manual IN 81 WAIT.
`timescale 1ns/1ps

module tb_floppy_ctrl_buf_sync;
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
  reg buf_ok = 0;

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

    // Arm before this slot's FB, but keep the track buffer unavailable.
    wait (pos == 10'd5);
    @(posedge clk);
    rdflag_set <= 1;
    @(posedge clk);
    rdflag_set <= 0;

    // FB passes while the buffer is not ready: no sync may be delivered and
    // the read pointer must stay at the address byte.
    wait (pos == 10'd33);
    repeat (2) @(posedge clk);
    check(!sync_ready, "FB must not be accepted while the buffer is filling");
    check(!data_ready, "IN 80 must not start before a valid sync");
    check(rd_ptr == 10'd34, "read pointer must stay at address byte");

    // Make the buffer ready early in the next slot; sync must latch there.
    wait (pos < 10'd5);
    buf_ok <= 1;
    wait (pos == 10'd33);
    repeat (2) @(posedge clk);
    check(sync_ready, "next ready FB must be accepted");
    check(rd_ptr == 10'd34, "read pointer must still be at address byte");

    wait (pos == 10'd34);
    repeat (2) @(posedge clk);
    check(data_ready, "address byte must be available after the valid sync");

    if (errors != 0) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end
endmodule
