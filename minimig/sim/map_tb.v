// Chipset address decoding against the map of TG68K.vhd, in every chip and slow RAM setting.
//   U=../MinimigAGA-MiST-TC64/rtl/minimig; iverilog -g2012 -o tb map_tb.v $U/gary.v \
//       $U/minimig_bankmapper.v ../minimig_sram_bridge.v && vvp tb
module tb; reg [23:1] a; reg [3:0] mc; reg rd=1,ovl=0; wire [23:1] ra; wire [3:0] c; wire [2:0] s; wire k,kx,k1; wire [7:0] bk; wire [22:1] pa; wire oe,we; wire r,h,l,h2,l2; integer b,m,z,bad=0,n=0; reg [22:19] cpu; reg [3:0] own[0:15];
gary g(.cpu_address_in(a),.dma_address_in(20'd0),.ram_address_out(ra),.cpu_data_out(16'd0),.custom_data_out(16'd0),.ram_data_out(16'd0),.a1k(1'b0),.cpu_rd(rd),.cpu_hwr(~rd),.cpu_lwr(~rd),.cpu_hwr2(1'b0),.cpu_lwr2(1'b0),.cpu_hlt(1'b0),.ovl(ovl),.dbr(1'b0),.dbwe(1'b0),.memory_config(mc),.ecs(1'b1),.hdc_ena(2'b0),.ram_rd(r),.ram_hwr(h),.ram_lwr(l),.ram_hwr2(h2),.ram_lwr2(l2),.sel_chip(c),.sel_slow(s),.sel_kick(k),.sel_kickext(kx),.sel_kick1mb(k1),.board_configured(6'd0),.toccata_base_addr(8'd0),.control_base_addr(8'd0));
minimig_bankmapper bm(.chip0(c[0]),.chip1(c[1]),.chip2(c[2]),.chip3(c[3]),.slow0(s[0]),.slow1(s[1]),.slow2(s[2]),.kick(k),.kickext(kx),.kick1mb(k1),.cart(1'b0),.drivesounds(1'b0),.ecs(1'b1),.memory_config(mc),.bank(bk));
minimig_sram_bridge br(.clk(1'b0),.c1(1'b0),.c3(1'b0),.bank(bk),.address_in(ra),.data_in(16'd0),.rd(r),.hwr(h),.lwr(l),.hwr2(1'b0),.lwr2(1'b0),._oe(oe),._we(we),.address(pa),.ramdata_in(16'hffff));
wire z2=a[23:21]>=1&&a[23:21]<=4; wire sk=a[23:19]==5'h1f||a[23:19]==5'h1c; // TG68K.vhd ramaddr
initial begin for(m=0;m<16;m=m+1) for(b=0;b<32;b=b+1) begin mc=m; a={b[4:0],18'h12345}; #1;
  cpu={z2, z2?a[21]:a[23], a[20]|(sk&~z2), a[19]};
  if(!oe) begin n=n+1; if(m==15) $display("$%h0000 bus -> %h0000%s",{b[4:0],3'd0},{1'b0,pa[22:19],3'd0},(pa[22:19]==cpu)?"":"  (CPU map differs)"); 
    if(pa[22]) begin bad=bad+1; $display("BAD bus above 4 MB mc=%h b=%h",m,b); end
    if(pa[22:19]!=cpu && (b>=4 || mc[1:0]==3)) begin bad=bad+1; $display("BAD cpu/bus differ mc=%h b=%h",m,b); end
    if(pa[18:1]!=a[18:1]) begin bad=bad+1; end end
  if(z2&&!cpu[22]) bad=bad+1; if(z2&&!oe) begin bad=bad+1; $display("BAD bus answers in Zorro II %h",b); end end
  a={5'h1e,18'h0}; #1 $display("$F00000 answers: %0d",!oe); ovl=1; a=0; #1 $display("overlay $0 -> %h0000",{1'b0,pa[22:19],3'd0});
  $display("%0d mapped cases, %0d errors",n,bad); $finish; end endmodule
