`timescale 1ps/1ps
// Two copies of the scandoubler with the same picture: one on an ideal memory, one on rotate_psram.
// Their outputs must be equal. The picture starts in the blanking: frame 1 gives the size to the
// scaler, frame 2 is stored and frame 3 shows it.
module tb;
parameter integer W=256, H=224, HT=384, VT=264, FRAMES=4, ROT=1, FILT=0, BREAK=0, OFF=0, START=32, WARM=0;   // WARM: start at frame 1 with the size known
localparam real T=1.0e6/96.0;
reg clk=0; always #(T/2) clk=~clk;
integer t=(H+1+(WARM?VT:0))*HT*16, px, py, f=0;
reg hb=1, vb=1, hs=1, vs=1; reg [2:0] r=0,g=0,b=0; reg [31:0] h;
reg run=0;
always @(posedge clk) if (run) begin
  if (t%16==0) begin
    px=(t/16)%HT; py=(t/16/HT)%VT; f=(t/16/HT)/VT;
    hb<=!(px<W); vb<=!(py<H); hs<=!(px>=W+40&&px<W+72); vs<=!(py>=H+12&&py<H+15);
    h=(px*32'd73856093)^(py*32'd19349663)^(f*32'd83492791); h=h^(h>>13); h=h*32'd1274126177;
    {r,g,b}<=h[24:16];
  end
  t=t+1;
end
wire [1:0] ireq, oreq, iack, oack; wire [1:0] ifr[2], ofr[2]; wire [10:0] irow[2],icol[2],orow[2],ocol[2]; wire [15:0] id[2], od[2];
wire [5:0] ro[2],go[2],bo[2]; wire hbo[2],vbo[2];
integer j; genvar i; generate for(i=0;i<2;i=i+1) begin:u
 scandoubler #(.HCNT_WIDTH(10),.COLOR_DEPTH(3)) sd(.clk_sys(clk),.bypass(1'b0),.rotateonly(1'b0),.ce_divider(4'd15),
  .pixel_ena_x1(),.pixel_ena_x2(),.pixel_ena(),.scanlines(2'd0),.rotation(ROT[1:0]),.hfilter(FILT[0]),.vfilter(FILT[0]),
  .hb_in(hb),.vb_in(vb),.hs_in(hs),.vs_in(vs),.r_in(r),.g_in(g),.b_in({b[1:0],b[1]}),
  .hb_out(hbo[i]),.vb_out(vbo[i]),.hs_out(),.vs_out(),.r_out(ro[i]),.g_out(go[i]),.b_out(bo[i]),
  .vidin_req(ireq[i]),.vidin_frame(ifr[i]),.vidin_row(irow[i]),.vidin_col(icol[i]),.vidin_d(id[i]),.vidin_ack(iack[i]),
  .vidout_req(oreq[i]),.vidout_frame(ofr[i]),.vidout_row(orow[i]),.vidout_col(ocol[i]),.vidout_d(od[i]),.vidout_ack(oack[i]));
 initial begin sd.framing.line_toggle=0; sd.rotate.fetch=0; sd.rotate.vidin_req=0; if(WARM) begin sd.rotate.in_xpos_max=W; sd.rotate.in_ypos_max=H-1; end
  for(j=0;j<1024;j=j+1) begin sd.rotate.linebuffer1[j]=0; sd.rotate.linebuffer2[j]=0; end end   // as the FPGA starts
end endgenerate
// ideal memory with the timing of scandoubler_sdram: 8 acks, pixel one clock later; one word every 4 clocks
reg [15:0] m[0:(1<<20)-1]; reg a=0,ad=0; reg [3:0] c=0; reg oa=0; reg [15:0] oq; reg [2:0] oc=0; reg [3:0] ow=0; integer xn=0;
// The frame changes with the first row of a picture, as in rotate_psram
reg of=0, orq=0; always @(posedge clk) begin orq<=oreq[0]; if(vbo[0]&&oreq[0]&&!orq) of<=ofr[0][0]; end
assign iack[0]=a; assign oack[0]=oa; assign od[0]=oq;
always @(posedge clk) begin ad<=a;
 if(c!=0) begin c<=c-1; if(c==5) a<=0; end else if(ireq[0]) begin c<=12; a<=1; end
 if(ad) m[{ifr[0][0],icol[0][9:0],irow[0][8:0]}]<=id[0];
`ifdef TRX
 if(oa&&(^oq===1'bx)) begin xn=xn+1; if(xn<6||xn%64==0) $display("X read f%0d px%0d py%0d frame%0d row%0d col%0d xmax%0d ymax%0d whole%0d",f,px,py,ofr[0][0],orow[0],ocol[0],u[0].sd.rotate.in_xpos_max,u[0].sd.rotate.in_ypos_max,u[0].sd.rotate.vi_whole); end
`endif
 oa<=0; oc<=oc+1;
 if(oc==0) begin if(ow!=0||oreq[0]) begin oa<=1; oq<=m[{of,orow[0][9:0],ocol[0][8:0]}]; ow<= ow!=0?ow-1:7; end end
 else if(oc==3) oc<=0;
end
wire [3:0] sio_f,sio_c; wire ce_f,pk_f,ce_c,pk_c; wire present,late;
reg init=1; integer k;
initial for(k=0;k<(1<<20);k=k+1) m[k]=0;
initial for(k=0;k<(1<<21);k=k+1) chip.mem[k]=8'h12+k[7:0];   // not a valid picture
rotate_psram #(.TEST_GAP(16'd999),.ROWS(W>256?320:256),.START(START)) dut(.hb(hbo[1]),.vb(vbo[1]),.clk(clk),.init(init),.present(present),.late(late),
 .vidin_req(ireq[1]),.vidin_frame(ifr[1]),.vidin_row(irow[1]),.vidin_col(icol[1]),.vidin_d(id[1]),.vidin_ack(iack[1]),
 .vidout_req(oreq[1]),.vidout_frame(ofr[1]),.vidout_row(orow[1]),.vidout_col(ocol[1]),.vidout_d(od[1]),.vidout_ack(oack[1]),
 .PSRAM_CLK(pk_f),.PSRAM_SIO(sio_f),.PSRAM_CE(ce_f));
assign #1200 ce_c=ce_f; assign #1200 pk_c=pk_f;
generate for(i=0;i<4;i=i+1) begin:p
 assign #1200 sio_c[i]=dut.psram.sio_oe[i]?dut.psram.sio_o[i]:1'bz;
 assign #600 sio_f[i]=(!OFF&&chip.oe&&chip.o[i]!==1'bx)?chip.o[i]:dut.psram.sio_oe[i]?dut.psram.sio_o[i]:1'b0;
end endgenerate
psram_model #(.TACLK(3500.0),.TKOH(1600.0)) chip(.clk(pk_c),.ce_n(ce_c),.sio(sio_c));
// the PSRAM must be quiet while the picture is on the screen
wire blk=hbo[0]|vbo[0]; integer vis=0,act=0,hc=0,first=9999,last=0,wmax=0,wn=0;
always @(posedge clk) begin hc<=hbo[0]?hc+1:0; wn<=dut.out_full?wn+1:0; if(run&&f>=2&&wn>wmax) wmax=wn;
 if(run&&f>=2&&!ce_f) begin if(blk) act=act+1; else vis=vis+1;
  if(hbo[0]&&!vbo[0]) begin if(hc<first) first=hc; if(hc>last) last=hc; end end end
integer cmp=0,bad=0,lates=0,qmax=0,lit=0;
always @(posedge clk) if(run) begin
 if(late&&f>=2) lates=lates+1;
 if(f>=3 && !hbo[0] && !vbo[0]) begin cmp=cmp+1; if(ro[0]!=0||go[0]!=0||bo[0]!=0) lit=lit+1;
  if({ro[0],go[0],bo[0]}!=={ro[1],go[1],bo[1]}) begin bad=bad+1; if(bad<4) $display("diff f%0d x%0d y%0d %h %h",f,px,py,{ro[0],go[0],bo[0]},{ro[1],go[1],bo[1]}); end end
 if(BREAK && f==3 && py==20) force dut.vidout_d=16'h1234; else if(BREAK) release dut.vidout_d;
end
initial begin repeat(9)@(posedge clk); init<=0;
 fork begin wait(present); end begin #(64'd600000000); end join_any
 if(!present) begin $display("OFF=%0d present=0",OFF); $finish; end
 run=1; wait(f==FRAMES);
 $display("%0dx%0d rot %0d filter %0d break %0d: %0d clocks compared (%0d lit), %0d different, late %0d, chip timing errors %0d",W,H,ROT,FILT,BREAK,cmp,lit,bad,lates,chip.errs);
 $display("  chip selected %0d clocks of the last frames, HBlank clocks %0d to %0d, a block written in %0d of %0d",act,first,last,wmax,8*HT*16);
 if(vis!=0||act==0) $display("ERROR: %0d accesses in the picture",vis);
 if(lit<cmp/4) $display("ERROR: the picture is black");
 $finish; end
endmodule
