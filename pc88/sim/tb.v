module tb(input use_fifo, input download, input iowr, input [7:0] iodata, output fifo_busy, output fifo_loaded, output [18:0] fifo_addr,
 input clk21m, input rclk, input emuclk, input plllocked, input rstn,
 input [18:0] LOADER_ADR, input [7:0] LOADER_WDAT, input LOADER_OE, input LOADER_WR, input LOADER_DONE, output LOADER_ACK,
 input kstb, input [7:0] kbyte, output krxs, output [7:0] krx, output kok, output [15:0] pc, output m1, output [7:0] dsp, input [9:0] dip,
 input [1:0] mounted, input [63:0] imgsize, output [31:0] lba, output [3:0] srd, output [3:0] swr, input [1:0] sack, input [8:0] baddr, input [7:0] bdout, output [7:0] bdin, input bwr, input [1:0] fdsync,
 output [7:0] r, output [7:0] g, output [7:0] b, output hs, output vs, output de, output ce, output [15:0] sndl);
 wire cke,cs,ras,cas,we,udq,ldq,ba1,ba0; wire [12:0] a; wire [15:0] dqo; wire oe; reg [15:0] dqi;
 // the framework's keyboard line, PS2DIV 600 as the port
 wire kclk,kdat,kclko,kdato; reg [15:0] kcnt=0; reg pclk=0;
 always @(posedge clk21m) if (kcnt==600) begin kcnt<=0; pclk<=~pclk; end else kcnt<=kcnt+1;
 user_io_ps2 #(.PS2_BIDIR(1),.PS2_FIFO_BITS(4)) kbd(.clk_sys(clk21m),.ps2_clk(pclk),.ps2_clk_i(kclko),.ps2_clk_o(kclk),.ps2_data_i(kdato),.ps2_data_o(kdat),.ps2_tx_strobe(kstb),.ps2_tx_byte(kbyte),.ps2_rx_strobe(krxs),.ps2_rx_byte(krx),.ps2_fifo_ready(kok));
 // text: DMA on, CRTC on, off by port 53, off by key, 80 columns, V1S converter, then its mode bits
 assign dsp={core.tdmaen,core.crtcen,core.textds,core.txten,core.hmode,core.tcnv_v1s,core.tmode,core.tvrmode};
 reg liow=1; integer ion=0; always @(posedge rclk) begin liow <= core.iorq_n|core.wr_n; if ($test$plusargs("io") && liow && !(core.iorq_n|core.wr_n) && ion<400 && (core.cpuadr[7:4]==3||core.cpuadr[7:4]==5||core.cpuadr[7:4]==6)) begin ion<=ion+1; $display("out %h,%h",core.cpuadr[7:0],core.cpudat_w); end end
 assign pc=core.cpuadr; assign m1=!core.m1_n && !core.mreq_n;
 wire [7:0] fd; wire fw; wire [18:0] fa; assign fifo_addr=fa;
 rom_fifo rom_fifo(.clk(clk21m),.download(download),.wr(iowr),.data(iodata),.busy(fifo_busy),.loaded(fifo_loaded),.ldr_addr(fa),.ldr_data(fd),.ldr_wr(fw),.ldr_ack(LOADER_ACK));
 PC88MiSTer core(.clk21m(clk21m),.rclk(rclk),.emuclk(emuclk),.plllocked(plllocked),.sysrtc(65'd0),.LOADER_ADR(use_fifo ? fa : LOADER_ADR),.LOADER_WDAT(use_fifo ? fd : LOADER_WDAT),.LOADER_OE(use_fifo ? fifo_busy : LOADER_OE),.LOADER_WR(use_fifo ? fw : LOADER_WR),.LOADER_DONE(use_fifo ? fifo_loaded : LOADER_DONE),.LOADER_ACK(LOADER_ACK),
  .PMEMDAT_I(dqi),.PMEMDAT_O(dqo),.PMEMDAT_OE(oe),.pMemCke(cke),.pMemCs_n(cs),.pMemRas_n(ras),.pMemCas_n(cas),.pMemWe_n(we),.pMemUdq(udq),.pMemLdq(ldq),.pMemBa1(ba1),.pMemBa0(ba0),.pMemAdr(a),
  .pPs2Clkin(kclk),.pPs2Datin(kdat),.pPs2Clkout(kclko),.pPs2Datout(kdato),.ps2_mouse(25'd0),.pJoyA(6'h3f),.pJoyB(6'h3f),
  .mist_mounted({2'b00,mounted}),.mist_readonly(4'd0),.mist_imgsize(imgsize),.mist_lba(lba),.mist_rd(srd),.mist_wr(swr),.mist_ack({2'b00,sack}),.mist_buffaddr(baddr),.mist_buffdout(bdout),.mist_buffdin(bdin),.mist_buffwr(bwr),
  .cmt_clk_sel(2'b00),.pFd_sync(fdsync),.pDip(dip),.pCoreConfig(5'd0),.pPsw(2'b11),.pCOM_RxD(1'b1),.pCOM_CTS(1'b1),.rstn(rstn),
  .pVideoR(r),.pVideoG(g),.pVideoB(b),.pVideoHS(hs),.pVideoVS(vs),.pVideoEn(de),.pVideoClk(ce),.pSndL(sndl),
  .pStrA(),.pStrB(),.cmt_mton(),.cmt_bs(),.cmt_mode(),.pLed(),.pMonDbus(),.pVideo24k(),.pSndR(),.pCOM_TxD(),.pCOM_RTS());
 // 4096 rows, 256 columns, burst of 2, CL2; commands are seen half a clock after they leave
 reg [15:0] mem[0:4194303] /*verilator public*/; reg [11:0] row[0:3]; reg [3:0] open=0;
 integer i; initial for (i=0;i<4194304;i=i+1) mem[i]=$urandom;
 wire [1:0] ba={ba1,ba0}; wire [21:0] ma={ba,row[ba],a[7:0]};
 reg v0=0,v1=0; reg [21:0] r0; reg [15:0] p1; reg rb=0; reg wb=0; reg [21:0] wa; integer err=0;
 always @(negedge rclk) if (cke) begin
  dqi <= v1 ? p1 : 16'hdead;
  v1 <= v0; p1 <= mem[r0];
  v0 <= 0; rb <= 0; wb <= 0;
  if (rb) begin v0 <= 1; r0 <= {r0[21:1], ~r0[0]}; end
  if (wb && cs) begin if (!ldq) mem[wa][7:0] <= dqo[7:0]; if (!udq) mem[wa][15:8] <= dqo[15:8]; end
  if (!cs) case ({ras,cas,we})
   3'b011: begin if (open[ba] && err<20) begin $display("ACT on open bank %0t",$time); err=err+1; end row[ba] <= a[11:0]; open[ba] <= 1; end
   3'b101: begin if (!open[ba] && err<20) begin $display("READ closed"); err=err+1; end v0 <= 1; r0 <= ma; rb <= 1; end
   3'b100: begin if ((!open[ba] || !oe) && err<20) begin $display("bad WRITE"); err=err+1; end if (!ldq) mem[ma][7:0] <= dqo[7:0]; if (!udq) mem[ma][15:8] <= dqo[15:8]; wb <= 1; wa <= {ma[21:1],~ma[0]}; end
   3'b010: if (a[10]) open <= 0; else open[ba] <= 0;
   3'b001: if (open!=0 && err<20) begin $display("REF with open bank"); err=err+1; end
   3'b000: if (a[11:0]!=12'h021) $display("MODE %h",a);
   default: ; endcase
 end
endmodule
