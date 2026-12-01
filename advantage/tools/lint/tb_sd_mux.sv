// TB: two drives' track buffers sharing the user_io block interface through sd_mux.
// Both buffers fill at the same time and both write back; each must get its own
// slot's data, and write-backs must reach the right slot and lba.
//
// iverilog -g2012 -o tb.out rtl/track_buf.sv rtl/sd_mux.sv tools/lint/tb_sd_mux.sv && vvp tb.out
`timescale 1ns/1ns
module tb_sd_mux;
  reg clk = 0, reset = 1;
  always #10 clk = ~clk;

  reg [1:0] active = 2'b00;
  reg [6:0] ltrk0 = 7'd3, ltrk1 = 7'd20;
  reg [3:0] rd_sec = 0;
  reg [9:0] rd_ptr = 35;
  reg wr_en0 = 0, wr_en1 = 0, commit0 = 0, commit1 = 0;
  reg [3:0] wr_sec = 0;
  reg [8:0] wr_off = 0;
  reg [7:0] wr_data = 0;

  wire [7:0] byte0, byte1;
  wire ok0, ok1, fl0, fl1;
  wire [31:0] lba0, lba1, sd_lba;
  wire rd0, rd1, wr0, wr1, ack0, ack1, st0, st1;
  wire [7:0] din0, din1, sd_din;
  wire [8:0] a0, a1;
  wire [1:0] sd_rd, sd_wr;
  reg sd_ack = 0;
  reg [8:0] sd_buff_addr = 0;
  reg [7:0] sd_dout = 0;
  reg sd_dout_strobe = 0;

  track_buf tb0(
    .clk(clk),
    .reset(reset),
    .active(active[0]),
    .ltrk(ltrk0),
    .mount_clr(1'b0),
    .rd_ptr(rd_ptr),
    .rd_sec(rd_sec),
    .byte_q(byte0),
    .buf_ok(ok0),
    .wr_en(wr_en0),
    .wr_sec(wr_sec),
    .wr_off(wr_off),
    .wr_data(wr_data),
    .wr_commit(commit0),
    .wr_commit_sec(wr_sec),
    .flushing(fl0),
    .sd_lba(lba0),
    .sd_rd(rd0),
    .sd_wr(wr0),
    .sd_ack(ack0),
    .sd_buff_addr(a0),
    .sd_dout(sd_dout),
    .sd_dout_strobe(st0),
    .sd_din(din0)
  );

  track_buf tb1(
    .clk(clk),
    .reset(reset),
    .active(active[1]),
    .ltrk(ltrk1),
    .mount_clr(1'b0),
    .rd_ptr(rd_ptr),
    .rd_sec(rd_sec),
    .byte_q(byte1),
    .buf_ok(ok1),
    .wr_en(wr_en1),
    .wr_sec(wr_sec),
    .wr_off(wr_off),
    .wr_data(wr_data),
    .wr_commit(commit1),
    .wr_commit_sec(wr_sec),
    .flushing(fl1),
    .sd_lba(lba1),
    .sd_rd(rd1),
    .sd_wr(wr1),
    .sd_ack(ack1),
    .sd_buff_addr(a1),
    .sd_dout(sd_dout),
    .sd_dout_strobe(st1),
    .sd_din(din1)
  );

  sd_mux mux(
    .clk(clk),
    .reset(reset),
    .lba0(lba0),
    .rd0(rd0),
    .wr0(wr0),
    .din0(din0),
    .ack0(ack0),
    .strobe0(st0),
    .addr0(a0),
    .lba1(lba1),
    .rd1(rd1),
    .wr1(wr1),
    .din1(din1),
    .ack1(ack1),
    .strobe1(st1),
    .addr1(a1),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr),
    .sd_din(sd_din),
    .sd_ack(sd_ack),
    .sd_dout_strobe(sd_dout_strobe),
    .sd_buff_addr(sd_buff_addr)
  );

  integer errors = 0;
  task fail(input [511:0] msg); begin $display("FAIL: %0s (t=%0t)", msg, $time); errors = errors + 1; end endtask

  function [7:0] img(input integer slot, input integer lba, input integer i);
    img = (slot * 101 + lba * 7 + i * 13 + (i >> 8)) & 8'hFF;
  endfunction
  function [7:0] pat(input integer tag, input integer i); pat = (tag * 31 + i * 5 + 8'hA5) & 8'hFF; endfunction

  // ---- mock user_io: one transfer at a time, slot from the active rd/wr bit ----
  integer n_rd[0:1], n_wr[0:1], wr_slot = -1, wr_lba = -1, both = 0, i, slot;
  reg [7:0] wr_img [0:511];
  reg wr_any_d = 0;
  always @(posedge clk) begin
    wr_any_d <= |sd_wr;
    if ((|sd_wr) & ~wr_any_d) sd_buff_addr <= 9'd0;
    if ((sd_rd[0] | sd_wr[0]) & (sd_rd[1] | sd_wr[1])) both = both + 1;
  end
  initial begin
    n_rd[0] = 0; n_rd[1] = 0; n_wr[0] = 0; n_wr[1] = 0;
    forever begin
      @(posedge clk);
      if ((|sd_rd) & ~sd_ack) begin
        repeat (20) @(posedge clk);
        slot = sd_rd[1] ? 1 : 0;
        n_rd[slot] = n_rd[slot] + 1;
        sd_ack <= 1;
        sd_buff_addr <= 0;
        for (i = 0; i < 512; i = i + 1) begin
          repeat (4) @(posedge clk);
          sd_dout <= img(slot, sd_lba, i);
          sd_dout_strobe <= 1;
          @(posedge clk);
          sd_dout_strobe <= 0;
          if (~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'b1;
        end
        repeat (3) @(posedge clk);
        sd_ack <= 0;
        sd_buff_addr <= 0;
      end else if ((|sd_wr) & ~sd_ack) begin
        repeat (20) @(posedge clk);
        wr_slot = sd_wr[1] ? 1 : 0;
        wr_lba = sd_lba;
        n_wr[wr_slot] = n_wr[wr_slot] + 1;
        sd_ack <= 1;
        for (i = 0; i < 512; i = i + 1) begin
          repeat (5) @(posedge clk);
          wr_img[i] = sd_din;
          repeat (3) @(posedge clk);
          if (~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'b1;
        end
        repeat (3) @(posedge clk);
        sd_ack <= 0;
        sd_buff_addr <= 0;
      end
    end
  end

  task check_track(input integer drv, input integer lba_base, input [255:0] what);
    integer s, k, bad;
    begin
      bad = 0;
      for (s = 0; s < 10; s = s + 1) begin
        rd_sec = s;
        for (k = 0; k < 512; k = k + 37) begin
          rd_ptr = 35 + k;
          @(posedge clk); @(posedge clk); #1;
          if ((drv ? byte1 : byte0) !== img(drv, lba_base + s, k)) bad = bad + 1;
        end
      end
      if (bad) begin $display("  %0d bad bytes", bad); fail(what); end
    end
  endtask

  task write_sector(input integer drv, input [3:0] sec, input integer tag);
    integer k;
    begin
      for (k = 0; k < 512; k = k + 1) begin
        @(negedge clk);
        wr_sec = sec; wr_off = k; wr_data = pat(tag, k);
        if (drv) wr_en1 = 1; else wr_en0 = 1;
        @(negedge clk);
        wr_en0 = 0; wr_en1 = 0;
      end
      @(negedge clk);
      if (drv) commit1 = 1; else commit0 = 1;
      @(negedge clk);
      commit0 = 0; commit1 = 0;
    end
  endtask

  task wait_idle;
    begin
      @(posedge clk);
      while (tb0.state != 0 || tb1.state != 0 || (|tb0.dirty) || (|tb1.dirty) || sd_ack || (|sd_rd) || (|sd_wr)) @(posedge clk);
    end
  endtask

  task check_wr(input integer slot, input integer lba, input integer tag, input [255:0] what);
    integer k, bad;
    begin
      bad = 0;
      if (wr_slot != slot || wr_lba != lba) begin $display("  slot %0d lba %0d", wr_slot, wr_lba); fail(what); end
      for (k = 0; k < 512; k = k + 1) if (wr_img[k] !== pat(tag, k)) bad = bad + 1;
      if (bad) begin $display("  %0d bad bytes", bad); fail(what); end
    end
  endtask

  initial begin
    repeat (4) @(posedge clk);
    reset = 0;

    // both drives fill at once
    active = 2'b11;
    wait (ok0 & ok1);
    wait_idle;
    if (n_rd[0] != 10 || n_rd[1] != 10) begin $display("  reads %0d/%0d", n_rd[0], n_rd[1]); fail("10 block reads per drive"); end
    if (both) fail("both slots requested at once");
    check_track(0, 30, "drive 1 holds its own track (slot 0, lba 30..39)");
    check_track(1, 200, "drive 2 holds its own track (slot 1, lba 200..209)");

    // drive 2 write-back, then drive 1
    write_sector(1, 4'd6, 1);
    wait_idle;
    check_wr(1, 206, 1, "drive 2 sector 6 -> slot 1 lba 206");
    write_sector(0, 4'd2, 2);
    wait_idle;
    check_wr(0, 32, 2, "drive 1 sector 2 -> slot 0 lba 32");
    if (n_wr[0] != 1 || n_wr[1] != 1) fail("one write-back per drive");

    // drive 1 refills on a step while drive 2 writes back
    ltrk0 = 7'd4;
    write_sector(1, 4'd1, 3);
    wait (ok0);
    wait_idle;
    check_track(0, 40, "drive 1 refilled track 4 during drive 2 write-back");
    check_wr(1, 201, 3, "drive 2 sector 1 -> slot 1 lba 201");
    if (both) fail("both slots requested at once");

    if (errors) $fatal(1, "%0d check(s) failed", errors);
    $display("TB PASS");
    $finish;
  end

  initial begin #200_000_000; $display("TIMEOUT"); $fatal(1, "timeout"); end
endmodule
