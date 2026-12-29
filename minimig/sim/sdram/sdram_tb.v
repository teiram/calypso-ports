`timescale 1ns/1ps
module tb;
`ifdef BIG
localparam AW=13;
`else
localparam AW=12;
`endif
reg clk=0, sck=0; reg [3:0] ph=0; reg rst=0, crst=0, pwr=0; wire present,pck,pce; wire [3:0] sio;
initial forever begin #4.464 clk=1; #4.464 clk=0; end                    // 112 MHz
initial begin #(8.928-`LEAD); forever begin #4.464 sck=1; #4.464 sck=0; end end // SDRAM_CLK 2.232 ns early
always @(posedge clk) ph<=ph+1;
wire clk7=&ph[3:2];
wire [15:0] dq; wire [12:0] a; wire [1:0] ba,dqm; wire [3:0] cs; wire we,ras,cas; wire rdy,ena,e28;
reg [25:1] ca=0; reg [1:0] st=1; reg lw=0,l=1,u=1; reg [15:0] wd=0; wire [15:0] rd;
reg [3:0] slow=0; wire ncs=(st==1)|slow[0]; wire step=!slow[0]&&(st==1||ena);
always @(posedge clk) slow <= #1 step?4'b0111:{1'b0,slow[3:1]};
reg [1:0] mode=0; reg cwe=1,coe=1; reg [22:1] cad=0; reg [11:0] cn=0; reg [1:0] gap=0; wire [15:0] crd; integer cops=0,cerr=0;
function [15:0] pat(input [22:1] x); pat={x[8:1],x[22:15]}^x[16:1]^16'h5a00; endfunction
always @(posedge clk) if(ph==11) begin
  if(mode==2&&!coe) begin cops=cops+1; if(crd!==pat(cad)) begin cerr=cerr+1; if(cerr<4) $display("  chipset read %h: %h, expected %h",{cad,1'b0},crd,pat(cad)); end end
  if(mode==1&&!cwe) cops=cops+1; gap<=gap+1;
  if(gap==0||mode==0) begin cwe<=1; coe<=1; end else begin cad<={1'b0,cn,3'b0,cn[5:0]}; cn<=cn+1; cwe<=mode!=1; coe<=mode==1; end end
sdram_ctrl dut(.sysclk(clk),.clk7_en(clk7),.clk28_en(e28),.reset_in(rst),.cache_rst(crst),.reset_out(rdy),.cache_inhibit(1'b0),.cacheline_clr(1'b0),.cpu_cache_ctrl(4'b0011),
 .sdaddr(a),.sd_cs(cs),.ba(ba),.sd_we(we),.sd_ras(ras),.sd_cas(cas),.dqm(dqm),.sdata(dq),
 .hostWR(16'd0),.hostAddr(24'd0),.hostce(1'b0),.hostwe(1'b0),.hostbytesel(4'hf),
 .chipAddr({1'b0,cad}),.chipL(cwe),.chipU(cwe),.chipL2(1'b1),.chipU2(1'b1),.chipRW(cwe),.chip_dma(coe),.chipWR(pat(cad)),.chipWR2(16'd0),.chipRD(crd),
 .rtgAddr(26'd0),.rtgce(1'b0),.rtgpri(1'b0),.audAddr(23'd0),.audce(1'b0),
 .cpuAddr(ca),.cpustate({lw,ncs,st}),.cpuL(l),.cpuU(u),.cpuWR(wd),.cpuRD(rd),.enaWRreg(e28),.cpuena(ena),.psram_init(~pwr),.psram_present(present),.PSRAM_CLK(pck),.PSRAM_SIO(sio),.PSRAM_CE(pce));
`include "psram_board.vh"
mt48lc16m16a2 m(.Dq(dq),.Addr(a[AW-1:0]),.Ba(ba),.Clk(sck),.Cke(1'b1),.Cs_n(cs[0]),.Ras_n(ras),.Cas_n(cas),.We_n(we),.Dqm(dqm));
reg [15:0] got; integer to;
task idle; begin st=1; l=1; u=1; repeat(`GAP) @(posedge clk); #2; end endtask
task go; begin to=0; @(negedge clk); @(negedge clk); while(!step&&to<3000) begin @(negedge clk); to=to+1; end
 if(to>=3000) begin $display("  CPU HANGS at %h",{ca,1'b0}); $finish; end #4 got=rd; @(posedge clk); #2; st=1; end endtask
`ifdef BIG
function [25:0] ph_(input [25:0] x); ph_ = x[22] ? {1'b0,x[22:21],2'b00,x[20:0]} : x; endfunction
`else
function [25:0] ph_(input [25:0] x); ph_ = x; endfunction
`endif
task w(input [25:0] x,input [15:0] v,input [1:0] n); begin idle; ca=ph_(x)>>1; wd=v; {u,l}=n; st=3; go; end endtask
task r(input [25:0] x,input i); begin idle; ca=ph_(x)>>1; u=0; l=0; st=i?0:2; go; end endtask
function [15:0] f(input [25:0] x); f=x[16:1]*16'h9e37^x[25:10]^16'h1; endfunction
integer i,bad,tot=0; reg [25:0] ad;
task res(input [8*22:1] s); begin $display("%s %0s",s,bad?"ERROR":"OK"); if(bad)$display("    %0d wrong",bad); tot=tot+(bad!=0); bad=0; end endtask
initial begin dut.writebuffer_ack=0; dut.slot1_write=0; dut.slot2_write=0; dut.refresh_pending=0; dut.refreshcnt=0; dut.rtg_extend=0; dut.snoop_act=0; dut.clk7_enD=0; end // registers power up as 0
integer t0,t1; initial begin #200 rst=1; pwr=1; wait(rdy); #190000 crst=1; $display("powerpack %0s",present?"found":"not found"); repeat(3000) @(posedge clk);
`ifdef NOPACK
 bad=present; for(i=0;i<40;i=i+1) begin w(26'h800000+i*4098,i,0); r(26'h800000+i*4098,i[0]); if(got!==16'hffff) bad=bad+1; w(26'h500000+i*4098,f(i),0); r(26'h500000+i*4098,0); if(got!==f(i)) bad=bad+1; end
 res("no powerpack"); $display("FAILED %0d",tot); $finish;
`endif
 bad=0; repeat(3000) @(posedge clk);
 for(i=0;i<256;i=i+1) w(i*2,f(i*2),0); for(i=0;i<256;i=i+1) begin r(i*2,0); if(got!==f(i*2)) begin bad=bad+1; if(bad<4) $display("  word %0d of the line: %h, expected %h (next word %h, previous %h)",i%8,got,f(i*2),f(i*2+2),f(i*2-2)); end end res("words, cached");
 for(i=0;i<4;i=i+1) begin r(26'h100000+i*16384,0); r(26'h100000+i*16384,1); end
 for(i=0;i<3000;i=i+1) begin ad=(i*26'd9998)&26'h7ffffe; w(ad,f(ad),0); end
 for(i=0;i<3000;i=i+1) begin ad=(i*26'd9998)&26'h7ffffe; r(ad,i[0]); if(got!==f(ad)) begin bad=bad+1; if(bad<4) $display("  %h: %h, expected %h",ad,got,f(ad)); end end res("spread over 8 MB");
 for(i=0;i<1024;i=i+1) w(26'h412340+i*2,f(i*2+7),0); for(i=0;i<8;i=i+1) begin r(26'h500000+i*16384,0); r(26'h500000+i*16384,1);end
 for(i=0;i<1024;i=i+1) begin r(26'h412340+i*2,1); if(got!==f(i*2+7)) bad=bad+1; end res("line fills, code");
 for(i=0;i<200;i=i+1) begin w(26'h600000+i*2,16'h1100+i,2'b10); w(26'h600000+i*2,16'h2200+i*256,2'b01); r(26'h700000+i*16384%26'h80000,0); r(26'h600000+i*2,0); if(got[7:0]!==((i)&255)||got[15:8]!==((16'h22+i)&255)) bad=bad+1; end res("bytes");
 mode=1; for(i=0;cops<4300;i=i+1) begin ad=26'h400000|((i*2654)&26'h3ffffe); w(ad,f(ad),0); r(ad,0); if(got!==f(ad)) bad=bad+1; end
 mode=2; cops=0; for(i=0;cops<4300;i=i+1) begin ad=26'h400000|(((i%600)*2654)&26'h3ffffe); r(ad,i[0]); if(got!==f(ad)) bad=bad+1; end mode=0; res("CPU while chipset runs");
 bad=cerr; res("chipset, banks 0 and 1"); for(i=0;i<4096;i=i+1) begin ad={3'd0,1'b0,i[11:0],3'b0,i[5:0],1'b0}; r(ad,0); if(got!==pat(ad[22:1])) begin bad=bad+1; if(bad<3) $display("  %h: %h, expected %h",ad,got,pat(ad[22:1])); end end res("CPU sees chipset data");

 // PSRAM: 800000-ffffff
 for(i=0;i<4000;i=i+1) begin ad=26'h800000|((i*26'd9998)&26'h7ffffe); if(ad<26'hfffff0) w(ad,f(ad),0); end
 for(i=0;i<4000;i=i+1) begin ad=26'h800000|((i*26'd9998)&26'h7ffffe); if(ad<26'hfffff0) begin r(ad,i[0]); if(got!==f(ad)) begin bad=bad+1; if(bad<4) $display("  %h: %h, expected %h",ad,got,f(ad)); end end end res("PSRAM, spread");
 for(i=0;i<1024;i=i+1) w(26'h912346+i*2,f(i*2+3),0); for(i=0;i<8;i=i+1) begin r(26'ha00000+i*16384,0); r(26'ha00000+i*16384,1); end
 for(i=1023;i>=0;i=i-1) begin r(26'h912346+i*2,i[3]); if(got!==f(i*2+3)) bad=bad+1; end res("PSRAM, line fills");
 for(i=0;i<300;i=i+1) begin w(26'hb00000+i*2,16'h1100+i,2'b10); w(26'hb00000+i*2,16'h2200+i*256,2'b01); r(26'hb00000+i*2,0); if(got[7:0]!==(i&255)||got[15:8]!==((16'h22+i)&255)) bad=bad+1; end
 for(i=0;i<4;i=i+1) r(26'hc00000+i*16384,0); for(i=0;i<300;i=i+1) begin r(26'hb00000+i*2,0); if(got[7:0]!==(i&255)||got[15:8]!==((16'h22+i)&255)) bad=bad+1; end res("PSRAM, bytes");
 for(i=0;i<300;i=i+1) begin lw=1; w(26'hd00000+i*6,f(i),0); lw=0; w(26'hd00000+i*6+2,f(i+7),0); w(26'h500000+i*2,f(i+9),0); end
 for(i=0;i<4;i=i+1) r(26'hc00000+i*16384,0); for(i=0;i<300;i=i+1) begin r(26'hd00000+i*6,0); if(got!==f(i)) bad=bad+1; r(26'hd00000+i*6+2,0); if(got!==f(i+7)) bad=bad+1; r(26'h500000+i*2,0); if(got!==f(i+9)) bad=bad+1; end res("PSRAM, long words");
 t0=$time; for(i=0;i<400;i=i+1) r(26'h480000+i*16,0); t1=$time; $display("  SDRAM: %0d ns per line read",(t1-t0)/400);
 t0=$time; for(i=0;i<400;i=i+1) r(26'h980000+i*16,0); t1=$time; $display("  PSRAM: %0d ns per line read",(t1-t0)/400);
 `ifndef NOPACK
 bad=chip.errs;
`endif
 res("PSRAM chip timing");
 $display("FAILED %0d",tot); $finish; end
endmodule
