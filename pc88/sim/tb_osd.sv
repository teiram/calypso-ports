// The OSD must stay on the same lines in every frame. iverilog -g2012 -o /tmp/t sim/tb_osd.sv
// rtl/vblank_gen.sv ../common/mist-modules/osd.v && vvp /tmp/t
`timescale 1ns/1ns
module tb_osd;
    reg clk = 0; always #5 clk = ~clk;
    reg [11:0] h = 0; reg [9:0] v = 0; integer frame = 0, first = -1, last = -1;
    wire de = h < 1920 && v < 400;
    wire vb; wire [3:0] r;
    vblank_gen #(.LINE(2400)) vg(.clk(clk), .de(de), .vblank(vb));
    reg sck = 0, ss = 1, di = 0; integer i; reg [7:0] c = 8'h41;
    initial begin ss = 0; #20 ss = 1; #20 ss = 0; for (i = 7; i >= 0; i = i - 1) begin di = c[i]; #20 sck = 1; #20 sck = 0; end #20 ss = 1; end
    osd #(.OSD_COLOR(3'b001), .USE_BLANKS(1'b1), .OUT_COLOR_DEPTH(4)) osd(.clk_sys(clk), .ce(1'b1), .SPI_SCK(sck), .SPI_SS3(ss), .SPI_DI(di), .rotate(2'b00),
        .R_in(4'd0), .G_in(4'd0), .B_in(4'd0), .HBlank(~de),
`ifdef OLD
        .VBlank(1'b0),
`else
        .VBlank(vb),
`endif
        .HSync(1'b0), .VSync(1'b0), .R_out(r), .G_out(), .B_out(), .osd_enable());
    // the FPGA powers up with zeros
    initial begin osd.h_cnt = 0; osd.v_cnt = 0; osd.hs_low = 0; osd.hs_high = 0; osd.vs_low = 0; osd.vs_high = 0; osd.cedetect.pixsz = 0; osd.cedetect.pixcnt = 0; end
    always @(posedge clk) begin
        if (osd.osd_de) begin if (first < 0) first = v; last = v; end
        h <= h + 1;
        if (h == 2399) begin h <= 0; v <= v + 1;
            if (v == 524) begin v <= 0; $display("frame %0d: OSD lines %0d to %0d", frame, first, last); frame = frame + 1; first = -1; last = -1; if (frame == 8) $finish; end end
    end
endmodule
