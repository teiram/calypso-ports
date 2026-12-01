// Regression test for the physical address byte.
//
// Boot PROM and CP/M share one read path: the byte at IN 80 position 34 is the
// address of the physical sector whose FBh sync was accepted, computed as
// ((cyl & 3) << 6) + (side << 4) + sec. There is no FD78h override: returning
// the expected byte instead of the physical sector's byte would hide real
// out-of-sync reads.
`timescale 1ns/1ps

module tb_floppy_ctrl_addr;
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
      .two_sided(2'b01),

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
  integer i;

  task automatic check(input cond, input [255:0] msg);
    if (!cond) begin
      $display("FAIL: %0s (pos=%0d rd_ptr=%0d data_const=%02X rd_sec=%0d ltrk=%0d)",
               msg, pos, rd_ptr, data_const, rd_sec, ltrk);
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

  task automatic read_sec4(input [7:0] expected, input [255:0] msg);
    // Arm early in physical sector 4, take its FBh, then inspect the address
    // byte that follows. rd_sec must name that same physical sector.
    wait (sec == 4'd4 && pos < 10'd5);
    @(posedge clk);
    rdflag_set <= 1;
    @(posedge clk);
    rdflag_set <= 0;

    wait (pos == 10'd33);
    repeat (2) @(posedge clk);
    check(sync_ready, "FBh must be ready for the armed read");

    @(posedge clk);
    sync_taken <= 1;
    @(posedge clk);
    sync_taken <= 0;
    @(posedge clk);                  // let the sampled pulse and NBA settle
    check(rd_sec == 4'd4, "rd_sec must latch the accepted physical sector");

    wait (pos == 10'd34);
    repeat (2) @(posedge clk);
    check(data_const == expected, msg);

    @(posedge clk);
    rdflag_clr <= 1;
    @(posedge clk);
    rdflag_clr <= 0;
  endtask

  initial begin
    repeat (4) @(posedge clk);
    reset <= 0;
    motors_on <= 1;
    @(posedge clk);

    dc_write(8'h21);              // drive 0, direction inward, step low

    // Boot-PROM style: cyl 0, side 0, sec 4 -> 0x04.
    read_sec4(8'h04, "cyl0 side0 sec4 address byte");

    // CP/M style after ten inward steps: cyl 10, side 0, sec 4 -> 0x84.
    for (i = 0; i < 10; i = i + 1) begin
      dc_write(8'h31);            // step high
      dc_write(8'h21);            // step low
    end
    check(ltrk == 7'd10, "physical track must be cyl10 side0");
    read_sec4(8'h84, "cyl10 side0 sec4 address byte");

    // Side 1 runs backwards: cylinder c is logical track 69 - c (loader ED72h),
    // which is how .NSI images are ordered. The side adds 10h to the address
    // byte: cyl 10, side 1, sec 4 -> 0x94.
    dc_write(8'h61);              // drive 0, side 1, direction inward, step low
    check(ltrk == 7'd59, "cyl10 side1 must be logical track 59");
    read_sec4(8'h94, "address byte for cyl10 side1 sec4");

    if (errors != 0) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end
endmodule
