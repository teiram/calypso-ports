// Regression test for the field phase inside the 20 ms sector slot.
//
// A real drive streams data continuously; the sector field itself must sit late
// enough that the CPU's OUT 82 always lands before the FBh sync, and early
// enough that the whole 512-byte field plus CRC ends inside the slot.
//
// The 8035 raises the sector mark 0.0-1.0 ms after the hole (its 0.96 ms timer
// ISR samples T0) and the loader needs about 0.5 ms from mark to OUT 82, so the
// arm lands 0.5-1.5 ms into the slot. Here CLK_HZ=480000 gives 480 clk/ms:
//
//   slot            9600 clk (20 ms)
//   STREAM_START     551 clk (1.149 ms)
//   FBh (pos 33)    1046 clk (2.179 ms)
//   last byte       8756 clk (18.24 ms)
//   worst-case arm   720 clk (1.50 ms)  -> must still get THIS slot's FBh
//
// A read armed after FBh must NOT be served by that field (the address byte
// would be the next physical sector's): it waits for the next slot and the
// the TB's late_arm monitor records the event.
`timescale 1ns/1ps

module tb_floppy_ctrl_field_phase;
  localparam CLK_HZ   = 480000;   // 15 clk/byte, 9600 clk/slot
  localparam ARM_WORST= 720;      // 1.50 ms into the slot
  localparam ARM_EARLY= 240;      // 0.50 ms into the slot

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
  // a read armed after this slot's FBh (and before its check byte)
  reg late_arm = 1'b0;
  always @(posedge clk) if (rdflag_set && dut.streaming && pos > 10'd33 && pos <= 10'd547) late_arm <= 1'b1;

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
  integer wrap_count = 0;
  always @(posedge clk) if (slot_wrap) wrap_count = wrap_count + 1;

  task automatic check(input cond, input [255:0] msg);
    if (!cond) begin
      $display("FAIL: %0s (pos=%0d rd_ptr=%0d sec=%0d rd_sec=%0d late=%0b)",
               msg, pos, rd_ptr, sec, rd_sec, late_arm);
      errors = errors + 1;
    end
  endtask

  task automatic dc_write(input [7:0] v);
    dc_din <= v;
    dc_wr  <= 1;
    @(posedge clk);
    dc_wr <= 0;
    @(posedge clk);
  endtask

  task automatic arm(input integer n_from_hole);
    repeat (n_from_hole) @(posedge clk);
    rdflag_set <= 1;
    @(posedge clk);
    rdflag_set <= 0;
    @(posedge clk);
  endtask

  task automatic disarm;
    rdflag_clr <= 1;
    @(posedge clk);
    rdflag_clr <= 0;
    @(posedge clk);
  endtask

  task automatic take_sync;
    sync_taken <= 1;
    @(posedge clk);
    sync_taken <= 0;
    @(posedge clk);
  endtask

  task automatic take_data;
    data_taken <= 1;
    @(posedge clk);
    data_taken <= 0;
    @(posedge clk);
  endtask

  // Start of a real slot: skip any partial hole created when the drive was
  // selected mid-slot.
  task automatic wait_slot;
    wait (!hole);
    @(posedge hole);
  endtask

  integer sec_at_arm;
  integer sec_at_sync;
  integer wraps_at_sync;

  initial begin
    repeat (4) @(posedge clk);
    reset <= 0;
    motors_on <= 1;
    @(posedge clk);
    dc_write(8'h01);              // select drive 0

    // ---------------------------------------------------------------- no arm --
    wait (pos < 10'd5);
    wait (pos == 10'd33);
    repeat (3) @(posedge clk);
    check(!sync_ready, "sync must stay dark with the read flag clear");
    check(!late_arm,  "late_arm must start clear");
    wait_slot;

    // ------------------------------------------- worst-case arm still gets FBh --
    // OUT 82 at 1.50 ms into the slot (8035 mark jitter + loader prologue).
    sec_at_arm = sec;
    arm(ARM_WORST);
    check(!sync_ready, "worst-case arm must not see an earlier sync");
    check(!late_arm,   "worst-case arm must not be flagged late");
    check(rd_flag,     "worst-case arm must set the read flag");

    wait (sync_ready);
    sec_at_sync = sec;
    check(pos == 10'd33, "sync must be latched at the FBh position");
    check(sec == sec_at_arm, "sync must belong to the slot that was armed");
    take_sync;
    check(rd_sec == sec_at_arm[3:0], "rd_sec must name the armed physical sector");
    check(rd_ptr == 10'd34, "rd_ptr must be at the address byte after IN 81");
    check(!data_ready, "address byte must not be readable at the sync position");
    wait (data_ready);
    check(pos == 10'd34, "address byte must become ready one byte after FBh");
    check(data_const == {4'b0, rd_sec}, "address byte must follow the accepted sector");
    disarm;

    // ------------------------------------- the whole field fits in its own slot --
    wait_slot;
    arm(ARM_EARLY);
    wait (sync_ready);
    check(pos == 10'd33, "early arm must get its own slot's FBh");
    check(!late_arm, "early arm must not be flagged late");
    take_sync;
    wraps_at_sync = wrap_count;
    while (rd_ptr < 10'd548) begin
      wait (data_ready);
      take_data;
    end
    check(rd_ptr == 10'd548, "field read must reach the CRC byte");
    check(pos == 10'd547, "CRC byte must arrive at the last field position");
    check(wrap_count == wraps_at_sync, "field must end inside the slot (no boundary crossing)");
    disarm;

    // -------------------------------------------------------- late arm must wait --
    wait_slot;
    wait (pos == 10'd40);         // after FBh, still inside the current field
    sec_at_arm = sec;
    rdflag_set <= 1;
    @(posedge clk);
    rdflag_set <= 0;
    @(posedge clk);
    check(late_arm, "arm after FBh must be seen as late");
    check(!sync_ready, "a late arm must not reuse this slot's sync");
    wait (sync_ready);
    check(pos == 10'd33, "a late arm must be served at the next slot's FBh");
    check(sec == ((sec_at_arm + 1) % 10), "a late arm slips exactly one slot");
    take_sync;
    check(rd_sec == ((sec_at_arm + 1) % 10), "rd_sec must follow the next slot's sector");
    disarm;

    if (errors != 0) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end
endmodule
