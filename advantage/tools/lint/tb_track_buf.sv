// TB: track_buf fill over a mock user_io sd_* stream + field read across all sectors
`timescale 1ns/1ns
module tb;
  reg clk = 0, reset = 1;
  always #10 clk = ~clk;   // 50 MHz

  reg         active = 0, mount_clr = 0;
  reg  [6:0]  ltrk = 7'h7F;
  reg  [3:0]  sec_idx = 0;
  reg  [3:0]  rd_sec = 0;
  reg  [9:0]  rd_ptr = 0;
  wire [7:0]  byte_q;
  wire        buf_ok;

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

    .wr_en(1'b0),
    .wr_sec(4'd0),
    .wr_off(9'd0),
    .wr_data(8'd0),
    .wr_commit(1'b0),
    .wr_commit_sec(4'd0),
    .flushing(),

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

  always @(posedge clk) begin
    if (dut.fill_we) $display("CAPTURE t=%0t a=%0d dout=%h state=%0d", $time, {dut.sec_cnt, dut.sd_buff_addr}, dut.sd_dout, dut.state);
  end

  always @(posedge clk) begin
    if (sd_dout_strobe) $display("strobe t=%0t addr=%0d ack=%b lba=%0d", $time, sd_buff_addr, sd_ack, sd_lba);
  end

  // ---- mock user_io sector-stream responder (DUT drives sd_rd/sd_wr) --------
  // Mirrors user_io.v exactly: the strobe consumer block clears sd_dout_strobe
  // and increments sd_buff_addr one cycle AFTER each strobe; the next byte is
  // presented at least one cycle later with the (already incremented) address.
  reg [1:0] end_cnt = 0;
  always @(posedge clk) begin
    if (sd_dout_strobe) begin
      sd_dout_strobe <= 1'b0;
      if (~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'b1;
      else end_cnt <= 2'd2;              // last byte seen -> transfer end follows
    end else if (end_cnt != 0) begin
      end_cnt <= end_cnt - 1'b1;
      if (end_cnt == 1) begin
        sd_ack       <= 1'b0;            // transfer end (user_io also clears the address)
        sd_buff_addr <= 9'd0;
      end
    end else if (sd_rd && !sd_ack) begin
      sd_ack       <= 1'b1;
      sd_buff_addr <= 9'd0;
    end else if (sd_rd && sd_ack) begin
      // present the byte for the CURRENT addr (strobe + data together)
      sd_dout        <= (sd_lba * 512 + sd_buff_addr) & 32'hFF;
      sd_dout_strobe <= 1'b1;
    end
  end

  task automatic step_track(input [6:0] t);
    integer s, o;
    begin
      @(negedge clk); ltrk = t; active = 1;
      // Regression: the old code retargeted res_ltrk at the start of a fill but
      // left buf_valid set, so buf_ok rose immediately and served stale BRAM
      // data. The buffer MUST stay invalid until the whole track is filled.
      @(posedge clk); @(negedge clk);
      if (buf_ok !== 1'b0) begin
        $display("ERROR buf_ok still high while filling track %0d", t);
        errors = errors + 1;
      end
      wait (buf_ok === 1'b1);          // fill completes (10 blocks)
      $display("track %0d filled at %0t", t, $time);
      @(negedge clk);
      // verify every byte of every sector via rd_ptr sweeps
      for (s = 0; s < 10; s = s + 1) begin
        sec_idx = s[3:0];
        rd_sec  = s[3:0];          // sector whose sync was accepted
        for (o = 0; o < 512; o = o + 1) begin
          rd_ptr = 35 + o; @(negedge clk);
          if (byte_q !== (((t*10 + s) * 512 + o) & 32'hFF)) begin
            $display("ERROR ltrk=%0d sec=%0d off=%0d: got %02x want %02x",
                     t, s, o, byte_q, ((t*10 + s) * 512 + o) & 32'hFF);
            errors = errors + 1;
          end
        end
      end
    end
  endtask

  initial begin
    #5_000_000;
    $display("WATCHDOG: state=%0d sec_cnt=%0d buf_valid=%0d res_ltrk=%0d sd_rd=%b sd_ack=%b addr=%0d ltrk=%0d active=%b pend=%b endcnt=%0d",
             dut.state, dut.sec_cnt, dut.buf_valid, dut.res_ltrk, sd_rd, sd_ack, sd_buff_addr, ltrk, active,
             end_cnt);
    $finish;
  end

  initial begin
    $dumpfile("tb_track_buf.vcd");
    $dumpvars(1, tb);
    $dumpvars(1, dut.state); $dumpvars(1, dut.sec_cnt); $dumpvars(1, dut.fill_we);
  end

  initial begin
    repeat (4) @(negedge clk);
    reset = 0;
    step_track(0);   // fill track 0 (ltrk 0)
    $display("mem[0]=%h mem[511]=%h mem[512]=%h mem[5119]=%h", dut.mem[0], dut.mem[511], dut.mem[512], dut.mem[5119]);

    // A read always uses the physical sector whose sync was accepted.
    sec_idx = 4'd7;
    rd_sec  = 4'd7;
    rd_ptr = 35; @(negedge clk);
    if (byte_q !== (((0*10 + 7) * 512 + 0) & 32'hFF)) begin
      $display("ERROR rd_sec data: got %02x want %02x", byte_q, ((0*10 + 7) * 512) & 32'hFF);
      errors = errors + 1;
    end

    step_track(1);   // step to track 1: new fill
    $display("done: errors=%0d", errors);
    if (errors == 0) $display("TB PASS");
    else $display("TB FAIL");
    $finish;
  end
endmodule
