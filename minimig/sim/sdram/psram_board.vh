// powerpack: 1.2 ns from the FPGA registers to the chip, 0.6 ns back
wire pck_c,pce_c; wire [3:0] sio_c; reg [3:0] so,soe; wire [3:0] back;
assign #1.2 pck_c=pck; assign #1.2 pce_c=pce;
always @(dut.psram_fastram.psram.sio_o) so<=#1.2 dut.psram_fastram.psram.sio_o; always @(dut.psram_fastram.psram.sio_oe) soe<=#1.2 dut.psram_fastram.psram.sio_oe;
genvar gi; generate for(gi=0;gi<4;gi=gi+1) begin:bo assign sio_c[gi]=soe[gi]?so[gi]:1'bz; end endgenerate
`ifdef NOPACK
reg [3:0] keep=0; always @(sio) if(sio!==4'bzzzz) keep=sio; assign (weak0,weak1) sio=keep; // the line keeps its charge
integer dummy; reg errs=0;
`else
psram_model #(.TACLK(3500.0),.TKOH(1600.0)) chip(.clk(pck_c),.ce_n(pce_c),.sio(sio_c));
assign #0.6 back=chip.o; reg oe_b=0; always @(chip.oe) oe_b<=#0.6 chip.oe; assign sio=oe_b?back:4'bzzzz;
`endif
