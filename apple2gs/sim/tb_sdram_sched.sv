// CPU read latency in sdram_burst.sv with the 3.5" track RAM traffic: native 5-tick CPU
// cycles (reads requested one clk_sys after phi2, writes at phi2, as apple2gs_calypso.sv)
// against track line reads (ch1) and track writes (ch2).
//   MODE 0: no track traffic (the reference)
//   MODE 1: ch1 and ch2 at any time
//   MODE 2: ch2 at any time, ch1 only two clk_sys after phi2
// Prints the worst latency from the CPU read request to ack3, in clk_mem clocks.
//   cd apple2gs/sim
//   for m in 0 1 2; do iverilog -g2012 -P tb_sdram_sched.MODE=$m -o tbs -s tb_sdram_sched \
//       tb_sdram_sched.sv ../sdram_burst.sv && vvp -n tbs; done
`timescale 1ns/1ps

module tb_sdram_sched;

parameter MODE = 0;
parameter CYCLES = 200000;

reg clk_mem = 1'b0;
always #4.365 clk_mem = ~clk_mem;
reg clk = 1'b0;
reg [1:0] div = 2'd0;
always @(posedge clk_mem) begin
    div <= div + 2'd1;
    if (div == 2'd3)
        clk <= ~clk;
end

wire [15:0] dq;
wire [12:0] a;
wire dqml;
wire dqmh;
wire [1:0] ba;
wire ncs;
wire nwe;
wire nras;
wire ncas;
wire sclk;
wire cke;

reg init = 1'b1;
reg req0 = 1'b0;
wire ack0;
reg req1 = 1'b0;
wire ack1;
reg req2 = 1'b0;
wire ack2;
reg req3 = 1'b0;
wire ack3;

sdram_burst sdram(
    .SDRAM_DQ(dq),
    .SDRAM_A(a),
    .SDRAM_DQML(dqml),
    .SDRAM_DQMH(dqmh),
    .SDRAM_BA(ba),
    .SDRAM_nCS(ncs),
    .SDRAM_nWE(nwe),
    .SDRAM_nRAS(nras),
    .SDRAM_nCAS(ncas),
    .SDRAM_CLK(sclk),
    .SDRAM_CKE(cke),
    .init(init),
    .clk(clk_mem),
    .addr0(24'h000100),
    .wrl0(1'b1),
    .wrh0(1'b0),
    .din0(16'h1234),
    .dout0(),
    .req0(req0),
    .ack0(ack0),
    .addr1(24'h200000),
    .wrl1(1'b0),
    .wrh1(1'b0),
    .din1(16'd0),
    .dout1(),
    .req1(req1),
    .ack1(ack1),
    .addr2(24'h200100),
    .wrl2(1'b1),
    .wrh2(1'b0),
    .din2(16'h5678),
    .dout2(),
    .req2(req2),
    .ack2(ack2),
    .addr3(24'h000200),
    .dout3(),
    .req3(req3),
    .ack3(ack3)
);

// CPU: phi2 every 5 clk_sys
reg [2:0] tick = 3'd0;
wire phi2 = tick == 3'd4;
reg phi2_d = 1'b0;
reg phi2_dd = 1'b0;
reg cyc_rd = 1'b0;
always @(posedge clk) begin
    tick <= tick == 3'd4 ? 3'd0 : tick + 3'd1;
    phi2_d <= phi2;
    phi2_dd <= phi2_d;
    if (!init) begin
        if (phi2) begin
            cyc_rd <= $random;
            if (!cyc_rd && ({$random} % 2))
                req0 <= ~req0;
        end
        if (phi2_d && cyc_rd)
            req3 <= ~req3;
    end
end

// latency of each CPU read
integer lat = 0;
integer lat_max = 0;
integer reads = 0;
reg rd_pend = 1'b0;
always @(posedge clk_mem) begin
    if (req3 != ack3) begin
        lat <= lat + 1;
        rd_pend <= 1'b1;
    end else if (rd_pend) begin
        rd_pend <= 1'b0;
        reads <= reads + 1;
        if (lat > lat_max)
            lat_max <= lat;
        lat <= 0;
    end
end

// track traffic, as busy as a track load plus line fills
integer gap = 0;
always @(posedge clk) begin
    if (!init && MODE != 0) begin
        if (req2 == ack2 && ({$random} % 4) == 0)
            req2 <= ~req2;
        if (req1 == ack1 && (MODE == 1 ? ({$random} % 3) == 0 : phi2_dd))
            req1 <= ~req1;
    end
end

initial begin
    repeat (400) @(posedge clk_mem);
    init <= 1'b0;
    repeat (5000) @(posedge clk_mem);
    lat_max = 0;
    repeat (CYCLES) @(posedge clk);
    $display("MODE %0d: %0d CPU reads, worst latency %0d clk_mem", MODE, reads, lat_max);
    $finish;
end

endmodule

// SDRAM clock output (only its presence matters here)
module altddio_out #(
    parameter extend_oe_disable = "OFF",
    parameter intended_device_family = "",
    parameter invert_output = "OFF",
    parameter lpm_hint = "",
    parameter lpm_type = "altddio_out",
    parameter oe_reg = "",
    parameter power_up_high = "OFF",
    parameter width = 1
) (
    input [width-1:0] datain_h,
    input [width-1:0] datain_l,
    input outclock,
    input outclocken,
    input aclr,
    input aset,
    input oe,
    input sclr,
    input sset,
    output [width-1:0] dataout,
    output oe_out
);
assign dataout = outclock ? datain_h : datain_l;
endmodule
