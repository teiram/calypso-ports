// TB: track_buf write path — CPU sector writes, dirty tracking and immediate
// write-back over a mock user_io sd_* interface (reads: cmd 17h, writes: 18h).
//
// iverilog -g2012 -o tb.out rtl/track_buf.sv tools/lint/tb_track_buf_write.sv && vvp tb.out
`timescale 1ns/1ns
module tb_track_buf_write;
  reg clk = 0, reset = 1;
  always #10 clk = ~clk;

  reg         active = 0, mount_clr = 0;
  reg  [6:0]  ltrk = 7'd5;
  reg  [3:0]  rd_sec = 0;
  reg  [9:0]  rd_ptr = 35;
  wire [7:0]  byte_q;
  wire        buf_ok, flushing;
  reg         wr_en = 0, wr_commit = 0;
  reg  [3:0]  wr_sec = 0, wr_commit_sec = 0;
  reg  [8:0]  wr_off = 0;
  reg  [7:0]  wr_data = 0;

  wire [31:0] sd_lba;
  wire        sd_rd, sd_wr;
  reg         sd_ack = 0;
  reg  [8:0]  sd_buff_addr = 0;
  reg  [7:0]  sd_dout = 0;
  reg         sd_dout_strobe = 0;
  wire [7:0]  sd_din;

  track_buf dut(
    .clk(clk),
    .reset(reset),

    .active(active),
    .ltrk(ltrk),
    .mount_clr(mount_clr),

    .rd_ptr(rd_ptr),
    .rd_sec(rd_sec),
    .byte_q(byte_q),
    .buf_ok(buf_ok),

    .wr_en(wr_en),
    .wr_sec(wr_sec),
    .wr_off(wr_off),
    .wr_data(wr_data),
    .wr_commit(wr_commit),
    .wr_commit_sec(wr_commit_sec),
    .flushing(flushing),

    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_dout(sd_dout),
    .sd_dout_strobe(sd_dout_strobe),
    .sd_din(sd_din)
  );

  integer errors = 0;
  task fail(input [511:0] msg); begin $display("FAIL: %0s (t=%0t)", msg, $time); errors = errors + 1; end endtask

  function [7:0] img(input integer lba, input integer i); img = (lba * 7 + i * 13 + (i >> 8)) & 8'hFF; endfunction
  function [7:0] pat(input integer tag, input integer i); pat = (tag * 31 + i * 5 + 8'hA5) & 8'hFF; endfunction

  // ---- mock user_io -----------------------------------------------------------
  integer n_rd = 0, n_wr = 0, last_wr_lba = -1;
  reg [7:0] wr_img [0:511];             // bytes the io controller received for the last write
  reg sd_wr_d = 0;
  integer i;
  always @(posedge clk) begin
    sd_wr_d <= sd_wr;
    if (sd_wr & ~sd_wr_d) sd_buff_addr <= 9'd0;  // user_io: fetch byte 0 on the sd_wr edge
  end
  initial begin
    forever begin
      @(posedge clk);
      if (sd_rd & ~sd_ack) begin                     // ---- cmd 17h: card -> FPGA
        repeat (20) @(posedge clk);
        n_rd = n_rd + 1;
        sd_ack <= 1; sd_buff_addr <= 0;
        for (i = 0; i < 512; i = i + 1) begin
          repeat (4) @(posedge clk);
          sd_dout <= img(sd_lba, i); sd_dout_strobe <= 1;
          @(posedge clk); sd_dout_strobe <= 0;
          if (~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'b1;
        end
        repeat (3) @(posedge clk);
        sd_ack <= 0; sd_buff_addr <= 0;
      end else if (sd_wr & ~sd_ack) begin            // ---- cmd 18h: FPGA -> card
        repeat (20) @(posedge clk);
        n_wr = n_wr + 1; last_wr_lba = sd_lba;
        sd_ack <= 1;
        for (i = 0; i < 512; i = i + 1) begin
          repeat (5) @(posedge clk);
          wr_img[i] = sd_din;                        // SPI loads spi_byte_out <= sd_din
          repeat (3) @(posedge clk);                 // clk_sd domain increments later
          if (~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'b1;
        end
        repeat (3) @(posedge clk);
        sd_ack <= 0; sd_buff_addr <= 0;
      end
    end
  end

  // buf_ok must never drop during a same-track flush
  reg watch_ok = 0;
  always @(posedge clk) if (watch_ok && !buf_ok) begin fail("buf_ok dropped during same-track flush"); watch_ok <= 0; end

  task cpu_write_sector(input [3:0] sec, input integer tag, input commit);
    integer k;
    begin
      for (k = 0; k < 512; k = k + 1) begin
        @(negedge clk); wr_en = 1; wr_sec = sec; wr_off = k; wr_data = pat(tag, k);
        @(negedge clk); wr_en = 0;
      end
      if (commit) begin
        @(negedge clk); wr_commit = 1; wr_commit_sec = sec;
        @(negedge clk); wr_commit = 0;
      end
    end
  endtask

  task check_sd_image(input integer lba, input integer tag, input [255:0] what);
    integer k, bad;
    begin
      bad = 0;
      if (last_wr_lba != lba) begin $display("  lba %0d expected %0d", last_wr_lba, lba); fail(what); end
      for (k = 0; k < 512; k = k + 1) if (wr_img[k] !== pat(tag, k)) bad = bad + 1;
      if (bad) begin $display("  %0d bad bytes, e.g. [0]=%h exp %h [511]=%h exp %h", bad,
                              wr_img[0], pat(tag, 0), wr_img[511], pat(tag, 511)); fail(what); end
    end
  endtask

  task check_stream(input [3:0] sec, input integer tag, input [255:0] what);
    integer k, bad;
    begin
      bad = 0; rd_sec = sec;
      for (k = 0; k < 512; k = k + 1) begin
        rd_ptr = 35 + k; @(posedge clk); @(posedge clk); #1;
        if (byte_q !== pat(tag, k)) bad = bad + 1;
      end
      if (bad) begin $display("  %0d bad stream bytes", bad); fail(what); end
    end
  endtask

  task wait_idle;
    begin
      @(posedge clk);
      while (dut.state != 0 || (|dut.dirty) || sd_ack || sd_rd || sd_wr) @(posedge clk);
    end
  endtask

  integer rd0, wr0;
  initial begin
    repeat (4) @(posedge clk); reset = 0;

    // 1. fill track 5
    active = 1; ltrk = 7'd5;
    wait (buf_ok); wait_idle;
    if (n_rd != 10) fail("initial fill: expected 10 block reads");

    // 2. one sector written + committed -> exactly that block written back, no refill
    rd0 = n_rd; wr0 = n_wr; watch_ok = 1;
    cpu_write_sector(4'd3, 1, 1);
    wait_idle; watch_ok = 0;
    if (n_wr - wr0 != 1) fail("single commit: expected 1 block write");
    if (n_rd != rd0) fail("same-track flush must not refill");
    check_sd_image(53, 1, "sector 3 written back to lba 53");
    check_stream(4'd3, 1, "written data readable from the track buffer");

    // 3. commits during a flush are not lost (same sector again + another sector)
    wr0 = n_wr; watch_ok = 1;
    cpu_write_sector(4'd6, 2, 1);
    wait (sd_ack);                                    // flush of sector 6 in progress
    cpu_write_sector(4'd6, 3, 1);                     // rewritten while being flushed
    cpu_write_sector(4'd9, 4, 1);
    wait_idle; watch_ok = 0;
    if (n_wr - wr0 != 3) begin $display("  writes=%0d", n_wr - wr0); fail("commits during flush: expected 3 block writes"); end
    check_stream(4'd6, 3, "sector 6 holds the second write");
    // the last block flushed must be the final contents of whichever sector went last
    if (last_wr_lba == 56) check_sd_image(56, 3, "final sector 6 image");
    else check_sd_image(59, 4, "final sector 9 image");

    // 4. motor off: committed data is still written back
    active = 0; wr0 = n_wr;
    cpu_write_sector(4'd1, 5, 1);
    wait_idle;
    if (n_wr - wr0 != 1) fail("flush with motor off");
    check_sd_image(51, 5, "sector 1 written back with motor off");
    active = 1;

    // 5. dirty sector + immediate step: flush old track first, then refill new one
    wr0 = n_wr; rd0 = n_rd;
    cpu_write_sector(4'd2, 6, 0);
    @(negedge clk); wr_commit = 1; wr_commit_sec = 4'd2; ltrk = 7'd6;
    @(negedge clk); wr_commit = 0;
    wait (buf_ok); wait_idle;
    if (n_wr - wr0 != 1) fail("track change: expected 1 write-back");
    check_sd_image(52, 6, "dirty sector of the OLD track written to its own lba");
    if (n_rd - rd0 != 10) fail("track change: expected a 10-block refill");
    rd_sec = 2; rd_ptr = 35; @(posedge clk); @(posedge clk); #1;
    if (byte_q !== img(62, 0)) fail("new track data after refill");

    if (errors) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end

  initial begin #50_000_000; $display("TIMEOUT state=%0d dirty=%b", dut.state, dut.dirty); $fatal(1, "timeout"); end
endmodule
