`timescale 1ns/1ps
// pram_save with the sequencing of user_io: load, save, clear and a second mount.
//   iverilog -g2012 -s tb_pram_save -o tb tb_pram_save.sv ../rtl/pram_save.sv && vvp -n tb
module tb_pram_save; reg clk=0; always #15 clk=~clk; reg reset=1, mrst=1, clr=0; wire restart; reg mnt=0; wire rd,wr; reg ack=0;
reg [8:0] ba=0; reg [7:0] bd; reg bs=0; reg [7:0] ev; wire [15:0] din; wire lw; wire [7:0] la,ld,sa; reg pw=0; wire ready;
reg [7:0] pram[0:255], img[0:511], im2[0:511]; integer i,e=0,restarts=0;
always @(posedge clk) if (bs && !ba[0]) ev <= bd;
always @(posedge clk) if (lw) pram[la] <= ld;
always @(posedge restart) restarts=restarts+1;
pram_save #(.CLK_HZ(20000)) d(.clk(clk),.reset(reset),.machine_reset(mrst),.clear(clr),.restart(restart),.img_mounted(mnt),.img_present(1'b1),
 .sd_rd(rd),.sd_wr(wr),.sd_ack(ack),.sd_buff_addr(ba[8:1]),.sd_buff_dout({bd,ev}),.sd_buff_din(din),.sd_buff_wr(bs&ba[0]),
 .load_wr(lw),.load_addr(la),.load_data(ld),.save_addr(sa),.save_data(pram[sa]),.pram_wr(pw),.ready(ready));
task serve; begin
 while (!(rd|wr)) @(posedge clk); repeat(50) @(posedge clk); #1;
 if (rd) begin ack=1; repeat(20) @(posedge clk); for(i=0;i<512;i=i+1) begin #1 bd=img[i]; bs=1; @(posedge clk); #1 bs=0; if(~&ba) ba=ba+1; repeat(9)@(posedge clk); end end
 else begin ack=1; ba=0; repeat(20) @(posedge clk); for(i=0;i<512;i=i+1) begin im2[i]= ba[0]?din[15:8]:din[7:0]; repeat(3)@(posedge clk); #1 if(~&ba) ba=ba+1; repeat(7)@(posedge clk); end end
 #1 ack=0; ba=0; repeat(400) @(posedge clk); end endtask
task cmp(input [8*8:1] n, input integer m); begin e=0; for(i=0;i<256;i=i+1) begin if (m==0 && pram[i]!==img[i]) e=e+1; if (m==1 && im2[i]!==pram[i]) e=e+1; if (m==2 && (im2[i]!==0||pram[i]!==0)) e=e+1; end
 for(i=256;i<512;i=i+1) if (m>0 && im2[i]!==0) e=e+1; $display("%0s errors %0d restarts %0d ready %b", n, e, restarts, ready); end endtask
initial begin for(i=0;i<512;i=i+1) img[i]=$random; repeat(5)@(posedge clk); #1 reset=0; @(posedge clk); #1 mnt=1; @(posedge clk); #1 mnt=0;
 repeat(20)@(posedge clk); #1 mrst=0; serve; cmp("load",0);
 pram[7]=8'hA5; pram[200]=8'h5A; #1 pw=1; @(posedge clk); #1 pw=0; serve; cmp("save",1);
 #1 clr=1; @(posedge clk); #1 clr=0; serve; cmp("clear",2);
 for(i=0;i<512;i=i+1) img[i]=$random; #1 mnt=1; @(posedge clk); #1 mnt=0; serve; cmp("remount",0); $finish; end
endmodule
