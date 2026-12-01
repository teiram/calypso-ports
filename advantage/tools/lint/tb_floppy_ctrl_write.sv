// Regression test for the floppy_ctrl write sequencer (OUT 83 / OUT 80).
//
// The loader's write field (EEACh): OUT 83, then OUT 80 x (34 x 00, FBh,
// address byte, 512 data bytes, check byte rol(c ^ b)), then IN 82. Checks:
//   * OUT 80 is paced at one byte per 32 us (wr_ready holding register)
//   * the 512 data bytes reach the track_buf port with offsets 0..511 and the
//     physical sector latched at OUT 83
//   * exactly one wr_commit, after the check byte; trailing bytes and IN 82 add none
//   * an early IN 82 after some data bytes still commits the sector
//   * wr_ready stays low while the track buffer is not ready
//
// iverilog -g2012 -o tb.out rtl/floppy_ctrl.sv tools/lint/tb_floppy_ctrl_write.sv && vvp tb.out
`timescale 1ns/1ps
module tb_floppy_ctrl_write;
  localparam CLK_HZ = 480000;              // 15 clk/byte, 9600 clk/slot
  localparam BYTE_CLKS = CLK_HZ/31250;

  reg clk = 0, reset = 1, motors_on = 0, dc_wr = 0, buf_ok = 1;
  reg [7:0] dc_din = 0;
  reg rdflag_clr = 0, wrflag_set = 0, wr_taken = 0;
  reg [7:0] wr_val = 0;
  wire wr_ready, wr_en, wr_commit;
  wire [3:0] wr_sec, wr_commit_sec;
  wire [8:0] wr_off;
  wire [7:0] wr_data;

  floppy_ctrl #(
      .CLK_HZ(CLK_HZ))
  dut(
      .clk(clk),
      .reset(reset),

      .dc_wr(dc_wr),
      .dc_din(dc_din),
      .rdflag_set(1'b0),
      .rdflag_clr(rdflag_clr),

      .wrflag_set(wrflag_set),
      .wr_taken(wr_taken),
      .wr_val(wr_val),
      .wr_ready(wr_ready),
      .wr_en(wr_en),
      .wr_sec(wr_sec),
      .wr_off(wr_off),
      .wr_data(wr_data),
      .wr_drv(),
      .wr_commit(wr_commit),
      .wr_commit_sec(wr_commit_sec),
      .wr_commit_drv(),

      .motors_on(motors_on),
      .mounted(2'b01),
      .two_sided(2'b00),

      .hole(),
      .serial_data(),
      .wp(),
      .track0(),

      .sync_taken(1'b0),
      .sync_ready(),
      .data_taken(1'b0),
      .data_val(8'h00),
      .buf_ok(buf_ok),
      .rd_sec(),
      .data_ready(),
      .data_from_buf(),
      .data_const(),

      .drv(),
      .ltrk0(),
      .ltrk1(),
      .rd_ptr(),
      .sel_mounted()
  );

  always #1 clk = ~clk;

  integer errors = 0;
  task fail(input [255:0] msg); begin $display("FAIL: %0s (t=%0t)", msg, $time); errors = errors + 1; end endtask

  function [7:0] pat(input integer i); pat = (i * 7 + 3) & 8'hFF; endfunction

  // monitor the track_buf port and commits
  integer n_en = 0, n_commit = 0, bad_data = 0, last_commit_sec = -1;
  always @(posedge clk) begin
    if (wr_en) begin
      if (wr_off !== n_en[8:0] || wr_data !== pat(n_en)) bad_data = bad_data + 1;
      n_en = n_en + 1;
    end
    if (wr_commit) begin n_commit = n_commit + 1; last_commit_sec = wr_commit_sec; end
  end

  // one CPU OUT 80: WAIT until wr_ready, then the cycle ends (wr_taken)
  integer t_last = -1000000, min_gap = 1000000;
  task out80(input [7:0] v);
    integer t;
    begin
      @(negedge clk);
      while (!wr_ready) @(negedge clk);
      t = $time / 2;
      if (t_last >= 0 && t - t_last < min_gap) min_gap = t - t_last;
      t_last = t;
      @(negedge clk); wr_taken = 1; wr_val = v;
      @(negedge clk); wr_taken = 0;
    end
  endtask

  task out83; begin @(negedge clk); wrflag_set = 1; @(negedge clk); wrflag_set = 0; t_last = -1; min_gap = 1000000; end endtask
  task in82;  begin @(negedge clk); rdflag_clr = 1; @(negedge clk); rdflag_clr = 0; end endtask

  integer k, c, sec_at_arm;
  initial begin
    repeat (4) @(posedge clk); reset = 0; motors_on = 1;
    @(negedge clk); dc_wr = 1; dc_din = 8'h01; @(negedge clk); dc_wr = 0;

    // --- full sector write in slot 4 ---------------------------------------
    wait (dut.sec_idx == 4'd4 && dut.slot_cnt > 200);
    sec_at_arm = dut.sec_idx;
    out83;
    for (k = 0; k < 34; k = k + 1) out80(8'h00);
    out80(8'hFB);
    out80({4'h0, 4'd4});                        // address byte cyl0/side0/sec4
    c = 0;
    for (k = 0; k < 512; k = k + 1) begin
      out80(pat(k));
      c = {pat(k) ^ c[7:0]} ; c = ((c << 1) | (c >> 7)) & 8'hFF;
    end
    out80(c[7:0]);                              // check byte
    repeat (4) @(posedge clk);
    if (n_en != 512) begin $display("  wr_en count %0d", n_en); fail("512 data bytes to track_buf"); end
    if (bad_data) begin $display("  %0d bad offset/data", bad_data); fail("data/offsets"); end
    if (wr_sec !== sec_at_arm[3:0]) fail("wr_sec must be the sector under the head at OUT 83");
    if (n_commit != 1 || last_commit_sec != 4) fail("one commit for sector 4 after the check byte");
    if (min_gap < BYTE_CLKS) begin $display("  min gap %0d clk", min_gap); fail("OUT 80 pacing below 32 us/byte"); end
    out80(8'h00);                               // trailing byte: ignored
    in82;
    repeat (4) @(posedge clk);
    if (n_en != 512 || n_commit != 1) fail("trailing byte / IN 82 must not write or commit");

    // --- early IN 82 after some data: partial write is committed -------------
    n_en = 0; bad_data = 0;
    wait (dut.sec_idx == 4'd7 && dut.slot_cnt > 200);
    out83;
    for (k = 0; k < 34; k = k + 1) out80(8'h00);
    out80(8'hFB); out80(8'h07);
    for (k = 0; k < 100; k = k + 1) out80(pat(k));
    if (n_commit != 1) fail("no commit before the sequence ends");
    in82;
    repeat (4) @(posedge clk);
    if (n_commit != 2 || last_commit_sec != 7) fail("early IN 82 commits the partial sector");

    // --- buffer not ready: OUT 80 must wait -----------------------------------
    buf_ok = 0;
    out83;
    repeat (200) begin @(posedge clk); if (wr_ready) begin fail("wr_ready while buf_ok=0"); disable fork; end end
    buf_ok = 1;
    repeat (2) @(posedge clk);
    if (!wr_ready) fail("wr_ready once the buffer is ready");
    in82;

    if (errors) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end

  initial begin #10_000_000; $fatal(1, "timeout"); end
endmodule
