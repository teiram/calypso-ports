`timescale 1ps/1ps
module pll(input inclk0, output c0, output c1, output locked);
assign c0 = $root.tb.clk_mem; assign c1 = $root.tb.clk_sys; assign locked = $root.tb.locked;
endmodule
module pll_video(input inclk0, output c0, output c1, output locked);
assign c0 = $root.tb.clk_vid; assign c1 = $root.tb.clk_psram; assign locked = $root.tb.locked;
endmodule
module altddio_out #(parameter width = 1)(input [width-1:0] datain_h, datain_l, input outclock, aclr, aset, oe, outclocken, sclr, sset, output [width-1:0] dataout, output oe_out);
assign dataout = datain_l;
endmodule
module i2s(input reset, input clk, input [31:0] clk_rate, output sclk, output lrclk, output sdata,
  input [15:0] left_chan, input [15:0] right_chan);
reg [15:0] old = 0; integer n = 0;
always @(posedge clk) begin old <= left_chan; if (left_chan != old) begin n = n + 1; if (n == 1 || n % 5000 == 0) $display("[%0d ms] audio changes %0d", $root.tb.ms, n); end end
endmodule
// SDRAM: one access per 8 clocks of clk_64, as rtl/sdram.v; 4M words (addr[22] ignored)
module sdram(output sd_clk, inout [15:0] sd_data, output [12:0] sd_addr, output [1:0] sd_dqm, output [1:0] sd_ba,
  output sd_cs, output sd_we, output sd_ras, output sd_cas, input init, input clk_64, input clk_8,
  input [15:0] din, output reg [15:0] dout, input [23:0] addr, input [1:0] ds, input oe, input we);
reg [15:0] mem [0:4194303]; reg [2:0] t = 0; reg oe_l, we_l; reg [21:0] row; integer rst = 0;
always @(posedge clk_64) begin
  if ((t == 7 && !clk_8) || (t == 0 && clk_8) || (t != 7 && t != 0)) t <= t + 1'd1;
  if (init) rst = 1023; else if (t == 7 && rst != 0) rst = rst - 1;
  if (rst == 0) begin
    if (t == 0) begin oe_l <= oe; we_l <= we; row <= {addr[21:8], 8'd0}; end
    if (t == 2 && we_l) begin
      if (ds[0]) mem[{row[21:8], addr[7:0]}][7:0] <= din[7:0];
      if (ds[1]) mem[{row[21:8], addr[7:0]}][15:8] <= din[15:8];
    end
    if (t == 2) row[7:0] <= addr[7:0];
    if (t == 6 && oe_l) dout <= mem[row];
  end
end
endmodule
// PSRAM controller: same interface and latencies as common/psram/psram.sv
module psram #(parameter MHZ = 108, CE_HIGH = 0, CAPTURE = 0, MAX_BURST = 1)(input clk, input init,
  output PSRAM_CLK, inout [3:0] PSRAM_SIO, output PSRAM_CE, input [22:0] addr, input [15:0] din, output reg [15:0] dout,
  input [1:0] wtbt, input rd, input we, output reg ready, input [5:0] rlen, output reg dvalid);
reg [15:0] mem [0:262143]; reg rs, rs2, ws, ws2; reg [22:0] a; reg [15:0] d; reg [1:0] b; reg [5:0] l;
integer c = 0; reg busy = 0, rw; reg [17:0] p; integer n;
initial ready = 1;
always @(posedge clk) begin
  rs <= rd; rs2 <= rs; ws <= we; ws2 <= ws; a <= addr; d <= din; b <= wtbt; l <= rlen; dvalid <= 0;
  if (!busy && ((rs & ~rs2) | (ws & ~ws2))) begin
    busy <= 1; ready <= 0; c = 0; rw <= ws & ~ws2; p <= a[18:1]; n = l;
    if (ws & ~ws2) begin if (b[0]) mem[a[18:1]][7:0] <= d[7:0]; if (b[1]) mem[a[18:1]][15:8] <= d[15:8]; end
  end else if (busy) begin
    c = c + 1;
    if (rw) begin if (c == 12) ready <= 1; if (c == 14) busy <= 0; end
    else if (c >= 20 && c % 4 == 0) begin dout <= mem[p]; p <= p + 1; dvalid <= 1; n = n - 1; if (n == 0) begin ready <= 1; busy <= 0; end end
  end
end
endmodule
module data_io #(parameter DOUT_16 = 0)(input clk_sys, input SPI_SCK, SPI_SS2, SPI_SS4, SPI_DI, inout SPI_DO,
  output reg ioctl_download, output reg [7:0] ioctl_index, output reg ioctl_wr, output reg [26:0] ioctl_addr, output reg [15:0] ioctl_dout);
reg [7:0] rom [0:524287]; integer f, r, i = -20000;
initial begin ioctl_download = 0; ioctl_wr = 0; ioctl_index = 0; f = $fopen("boot0.rom", "rb"); r = $fread(rom, f); $fclose(f); end
always @(posedge clk_sys) begin
  ioctl_wr <= 0;
  i = i + 1;
  if (i == 0) ioctl_download <= 1;
  if (i > 0 && i % 22 == 0 && i / 22 <= 262144) begin ioctl_wr <= 1; ioctl_addr <= (i / 22 - 1) * 2; ioctl_dout <= {rom[(i/22-1)*2+1], rom[(i/22-1)*2]}; end
  if (i == 22 * 262144 + 100) begin ioctl_download <= 0; $display("[%0d ms] ROM loaded", $root.tb.ms); end
  if (i > 22 * 262144 + 200) i = 22 * 262144 + 200;
end
endmodule
// block device with the sequencing of user_io.v: slot ack first, then 512 bytes
module user_io #(parameter STRLEN = 0, SD_IMAGES = 2, FEATURES = 0)(input clk_sys, clk_sd, SPI_SS_IO, SPI_CLK, SPI_MOSI, output SPI_MISO,
  input [STRLEN*8-1:0] conf_str, output reg [31:0] status, output [1:0] buttons, output key_strobe, output [7:0] key_code, output key_pressed, key_extended,
  output [8:0] mouse_x, mouse_y, output [7:0] mouse_flags, output mouse_strobe, input sd_sdhc, input [31:0] sd_lba, input [SD_IMAGES-1:0] sd_rd, sd_wr,
  output reg [SD_IMAGES-1:0] sd_ack_x, output reg [8:0] sd_buff_addr, output reg [7:0] sd_dout, output reg sd_dout_strobe, input [7:0] sd_din,
  output reg [SD_IMAGES-1:0] img_mounted, output reg [63:0] img_size);
integer mem = 0, mem2 = 0, rst = 0, flop = 0, fdone = 0;
initial begin r = $value$plusargs("mem=%d", mem); r = $value$plusargs("rst=%d", rst); r = $value$plusargs("mem2=%d", mem2); r = $value$plusargs("flop=%d", flop); end
assign buttons = 0; assign key_strobe = 0; assign mouse_strobe = 0;
integer f[3], r, n = 0, st = 0, slot, lba, reads = 0, writes = 0, rel = 0; reg [7:0] buf_[0:511]; reg wrt; reg [63:0] size[3];
initial begin
  status = 1; sd_ack_x = 0; sd_buff_addr = 0; sd_dout_strobe = 0; img_mounted = 0;
  f[0] = $fopen("disk.img", "r+b"); f[1] = $fopen("pram.img", "r+b"); f[2] = $fopen("floppy.img", "r+b");
  for (r = 0; r < 3; r = r + 1) if (f[r] != 0) begin n = $fseek(f[r], 0, 2); size[r] = $ftell(f[r]); end else size[r] = 0;
  n = 0;
end
always @(posedge clk_sys) begin
  if (sd_dout_strobe && ~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'd1;
  sd_dout_strobe <= 0; img_mounted <= 0;
  if (rel < 6100000) rel = rel + 1;
  if (rel == 6000000) begin img_size <= size[0]; if (size[0] != 0) img_mounted[0] <= 1; end
  if (rel == 6000100) begin img_size <= size[1]; if (size[1] != 0) img_mounted[1] <= 1; end
  if ((flop == 0 ? rel == 6000200 : $root.tb.ms == flop) && size[2] != 0 && !fdone) begin img_size <= size[2]; img_mounted[2] <= 1; fdone = 1; $display("[%0d ms] floppy mounted", $root.tb.ms); end
  if (rel == 6001000) status <= mem << 11;
  if (rst != 0 && $root.tb.ms == rst) begin status <= (mem2 << 11) | 1; end
  if (rst != 0 && $root.tb.ms == rst + 1) status <= mem2 << 11;
  if (rel > 6001000 && $root.tb.nmi) status[5] <= 1;
  n = n + 1;
  case (st)
  0: if (n > 3000 && (|sd_rd || |sd_wr)) begin
      for (slot = SD_IMAGES - 1; slot > 0 && !(sd_rd[slot] | sd_wr[slot]); slot = slot - 1); lba = sd_lba; wrt = sd_wr[slot]; st = 1; n = 0;
      r = $fseek(f[slot], lba * 512, 0);
      if (!wrt) begin r = $fread(buf_, f[slot]); reads = reads + 1; end else writes = writes + 1;
      if (reads + writes < 12 || (reads + writes) % 100 == 0 || slot == 1 || (slot >= 2 && reads % 10 == 0)) $display("[%0d ms] sd slot %0d %s lba %0d (rd %0d wr %0d)", $root.tb.ms, slot, wrt ? "write" : "read", lba, reads, writes);
    end
  1: begin
      if (n == 1) sd_ack_x[slot] <= 1;
      if (n == 10) sd_buff_addr <= 0;
      if (!wrt) begin
        if (n >= 40 && (n - 40) % 11 == 0 && (n - 40) / 11 < 512) begin sd_dout <= buf_[(n - 40) / 11]; sd_dout_strobe <= 1; end
      end else if (n >= 40 && (n - 40) % 11 == 0 && (n - 40) / 11 < 512) buf_[(n - 40) / 11] = sd_din;
      else if (wrt && n >= 40 && (n - 40) % 11 == 3 && ~&sd_buff_addr) sd_buff_addr <= sd_buff_addr + 1'd1;
      if (n == 40 + 512 * 11 + 10) begin
        sd_ack_x <= 0; sd_buff_addr <= 0; st = 0; n = 0;
        if (wrt) begin r = $fseek(f[slot], lba * 512, 0); for (r = 0; r < 512; r = r + 1) $fwrite(f[slot], "%c", buf_[r]); $fflush(f[slot]); end
      end
    end
  endcase
end
endmodule
module mist_video #(parameter COLOR_DEPTH = 8, SD_HCNT_WIDTH = 9, USE_BLANKS = 0, OSD_COLOR = 0, OUT_COLOR_DEPTH = 4, BIG_OSD = 0)(input clk_sys, SPI_SCK, SPI_SS3, SPI_DI,
  input [7:0] R, G, B, input HBlank, VBlank, HSync, VSync, output [3:0] VGA_R, VGA_G, VGA_B, output VGA_VS, VGA_HS, input [2:0] ce_divider,
  input scandoubler_disable, no_csync, input [1:0] scanlines, input ypbpr);
integer fr = 0, fd = 0, n = 0, i; reg vb_d = 0; reg [7:0] px [0:921599]; reg on = 0;
always @(posedge clk_sys) begin
  vb_d <= VBlank;
  if (!HBlank && !VBlank && n < 921600) begin if (on) begin px[n] = R; px[n+1] = G; px[n+2] = B; end n = n + 3; end
  if (VBlank && !vb_d) begin
    if (on && n == 921600) begin
      fd = $fopen($sformatf("f%05d.ppm", fr), "wb"); $fwrite(fd, "P6 640 480 255\n");
      for (i = 0; i < 921600; i = i + 1) $fwrite(fd, "%c", px[i]); $fclose(fd);
    end
    fr = fr + 1; n = 0; on = fr % 60 == 0;
  end
end
endmodule
module tb(input clk_mem, clk_sys, clk_vid, clk_psram, locked, nmi, input [31:0] ms);
wire [7:0] LED;
maclc_calypso dut(.CLK12M(1'b0), .LED(LED), .SPI_SCK(1'b0), .SPI_DI(1'b0), .SPI_SS2(1'b1), .SPI_SS3(1'b1), .CONF_DATA0(1'b1), .AUDIO_IN(1'b0),
  .VGA_R(), .VGA_G(), .VGA_B(), .VGA_HS(), .VGA_VS(), .SPI_DO(), .I2S_BCK(), .I2S_LRCK(), .I2S_DATA(), .SDRAM_A(), .SDRAM_DQ(), .SDRAM_DQML(), .SDRAM_DQMH(),
  .SDRAM_nWE(), .SDRAM_nCAS(), .SDRAM_nRAS(), .SDRAM_nCS(), .SDRAM_BA(), .SDRAM_CLK(), .SDRAM_CKE(), .PSRAM_CLK(), .PSRAM_SIO(), .PSRAM_CE());
// progress: CPU position, video mode and frame buffer health
reg [31:0] ring [0:8191]; reg [12:0] rp = 0; reg asd = 1; integer k, dumps = 0; integer lvl[1:7];
// last CPU cycles, dumped when a self-test reports a failure
always @(posedge clk_sys) begin
  asd <= dut._cpuAS;
  if (asd && !dut._cpuAS) begin
    ring[rp] <= {dut.cpuFC, dut._cpuRW, 4'd0, dut.cpuAddr[23:0]}; rp <= rp + 1;
    if (dut.cpuFC == 6 && (dut.cpuAddr[23:0] == 24'ha48cda || dut.cpuAddr[23:0] == 24'ha4638c || dut.cpuAddr[23:0] == 24'ha498ca) && dumps < 4) begin
      dumps = dumps + 1; $display("[%0d ms] FAIL at %h", ms, dut.cpuAddr);
      for (k = 0; k < 16; k = k + 1) $write(" %h", dut.tg68k.tg68k.regfile[k]); $write("\n");
      for (k = 8191 - 1500; k < 8192; k = k + 1) $display("R %h", ring[13'(rp + 1 + k)]);
    end
  end
end
// CPU exceptions (vector fetches 3 to 11, A-line excluded; the ROM probes with bus errors), with the cycles before the first ones
integer exc = 0;
always @(posedge clk_sys) if (asd && !dut._cpuAS && dut._cpuRW && dut.cpuFC == 5 && !dut.memoryOverlayOn &&
    dut.tg68_a >= 12 && dut.tg68_a < 'h30 && dut.tg68_a[1:0] == 0 && dut.tg68_a != 'h28 && exc < 12) begin
  exc = exc + 1; $display("[%0d ms] EXCEPTION vector %0d", ms, dut.tg68_a[7:2]);
  for (k = 0; k < 16; k = k + 1) $write(" %h", dut.tg68k.tg68k.regfile[k]); $write("\n");
  for (k = 8191 - 700; k < 8192; k = k + 1) $write(" %h", ring[13'(rp + 1 + k)]); $write("\n");
end
// CPU state per enabled clock, dumped with the first F-line (vector 11) and around the first interrupt acknowledge
`define K dut.tg68k.tg68k
reg [255:0] cst [0:1023]; reg [9:0] cp = 0; integer fl = 0, ia = 0, left = 0;
task dump(input integer n); for (k = 1024 - n; k < 1024; k = k + 1) $display("S %h", cst[10'(cp + k)]); endtask
always @(posedge clk_sys) if (dut.tg68k.tg68_clkena) begin
  cst[cp] <= {`K.addr_out, `K.data_in, `K.data_write, `K.opcode, `K.exe_opcode, 2'd0, `K.busstate, 1'b0, `K.FC, 1'b0, `K.IPL, `K.interrupt, `K.trap_interrupt, `K.trap_1111, `K.trap_berr,
    `K.berr, `K.make_berr, `K.trap_trace, `K.make_trace, 1'b0, `K.micro_state, dut.cpuAddr, dut.cpu_din, 4'd0, dut._cpuVPA, dut.iack, dut.cpu_berr, dut._cpuAS};
  cp <= cp + 1;
  if (left != 0) begin left = left - 1; if (left == 0) begin $display("[%0d ms] STATE", ms); dump(120); end end
end
always @(posedge clk_sys) if (asd && !dut._cpuAS) begin
  if (dut.cpuFC == 5 && dut._cpuRW && dut.tg68_a == 'h2c && !dut.memoryOverlayOn && fl == 0) begin fl = 1; left = 10; end
  if (dut.iack && ia < 2) begin ia = ia + 1; left = 40; end
end
// every VRAM write of the CPU to a visible column must have gone into the FIFO once, with its final data
integer vw = 0, lost = 0, wrong = 0, shadow_bad = 0; reg [35:0] got, fin; reg isw = 0; reg gotv = 0; reg vis = 0;
always @(posedge clk_sys) begin
  if (dut.vram_wr) begin got <= {dut.vram_psram.wr_be, dut.vram_waddr, dut.memoryDataOut}; gotv <= 1; end
  if (!dut._cpuAS) begin vis <= dut.addrController.vram_col_visible; isw <= dut.selectVRAM & ~dut._cpuRW; fin <= {~dut._cpuUDS, ~dut._cpuLDS, dut.vram_waddr, dut.memoryDataOut}; end
  if (dut._cpuAS && !asd) begin
    if (isw && vis) begin vw = vw + 1;
      if (!gotv) begin lost = lost + 1; if (lost < 10) $display("[%0d ms] LOST %h", ms, fin); end
      else if (got !== fin && fin[35:34] != 0) begin wrong = wrong + 1; if (wrong < 10) $display("[%0d ms] WRONG got %h final %h", ms, got, fin); end
    end
    gotv <= 0; isw <= 0;
  end
end
// low memory globals: at the bottom of the SIMM, or of the board without one
function [31:0] lowlong(input [21:0] a);
  reg [21:0] w; begin w = (dut.ram_cfg[7:6] != 0 ? 22'h100000 : 22'h0) + a[21:1]; lowlong = {dut.sdram.mem[w], dut.sdram.mem[w + 1]}; end
endfunction
integer pushes = 0, holds = 0, late = 0, maxlvl = 0; reg [31:0] last = 0;
always @(posedge clk_sys) begin
  if (dut.vram_wr) pushes = pushes + 1;
  if (dut.vram_hold) holds = holds + 1;
  if (dut.vram_psram.level > maxlvl) maxlvl = dut.vram_psram.level;
  if (ms >= last + 250) begin last <= ms; $display("[%0d ms] pc %h reset %b mode %0d vram writes %0d hold %0d fifo max %0d late %0d vw %0d lost %0d wrong %0d", ms, dut.cpuAddr, dut._cpuReset, dut.video_config[2:0], pushes, holds, maxlvl, late, vw, lost, wrong);
  $display("    ram config %h (rom wrote %h) MemTop %h BufPtr %h", dut.ram_cfg, dut.v8_ram_config, lowlong('h108), lowlong('h10c)); end
end
// floppy: SWIM accesses, acked fetches, head of the internal drive, its sense lines
`define FI dut.dataController.sw.floppyInt
integer swim_acc = 0, facks = 0; reg sel_d = 0; reg [6:0] ftrk = 0; reg fside = 0, fmot = 0, fins = 0, fcst = 1, fsw = 0;
always @(posedge clk_sys) begin
  sel_d <= dut.selectIWM & ~dut._cpuAS;
  if (dut.selectIWM && !dut._cpuAS && !sel_d) swim_acc = swim_acc + 1;
  if (dut.dskReadAckInt && dut.clk8_en_p) facks = facks + 1;
  if (`FI.driveTrack != ftrk || `FI.driveSide != fside || `FI.motor != fmot) begin
    ftrk <= `FI.driveTrack; fside <= `FI.driveSide; fmot <= `FI.motor;
    $display("[%0d ms] floppy track %0d side %0d motor %0d", ms, `FI.driveTrack, `FI.driveSide, `FI.motor);
  end
  if (dut.disk_insert != fins || `FI.driveRegs[1] != fcst || `FI.disk_switched != fsw) begin
    fins <= dut.disk_insert; fcst <= `FI.driveRegs[1]; fsw <= `FI.disk_switched;
    $display("[%0d ms] floppy insert %b cstin %b switched %b eject %b", ms, dut.disk_insert, `FI.driveRegs[1], `FI.disk_switched, dut.disk_eject[0]);
  end
  if (ms >= last + 250) $display("    floppy swim accesses %0d acked %0d loader %0d start %0d", swim_acc, facks, dut.floppy_sd.state, dut.floppy_sd.buf_start);
end
always @(posedge clk_psram) if (dut.vram_psram.line_pend && dut.vram_psram.state == 0 && dut.vram_psram.left != 0) late = late + 1;
endmodule
