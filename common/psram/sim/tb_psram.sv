`timescale 1ps/1ps
// psram.sv against psram_model: random word and byte accesses checked
// against a shadow memory. Board delays: TOUT from the FPGA output registers
// to the chip pins (PSRAM_CLK and data alike), TIN from the chip pins to the
// capture register. Defaults put the read window at 5.3 ns .. T + 3.4 ns
// after the launching clk edge, as measured on the powerpack.
//   iverilog -g2012 -P tb_psram.MHZ=144 -o tb -s tb_psram tb_psram.sv \
//       psram_model.v altddio_out.v ../psram.sv && vvp -n tb
module tb_psram;
parameter real MHZ_R = 108.0;
parameter integer BURST = 1;                  // > 1: some reads are bursts of up to BURST words
parameter integer MHZ = 108, CAPTURE = 0, N = 4000, SLOW = 0, STOP_CLK = 0;
parameter real TOUT = 1200.0, TIN = 600.0, TACLK = 3500.0, TKOH = 1600.0;
real T = 1.0e6 / MHZ_R;
reg clk = 0;
always begin #(T / 2) clk = ~clk; end

wire [3:0] sio_f, sio_c;
wire ce_f, pclk_f, ce_c, pclk_c;
assign #(TOUT) ce_c = ce_f;
assign #(TOUT) pclk_c = pclk_f;
reg [3:0] junk = 4'b0101;
always #137 junk = ~junk ^ {junk[2:0], junk[3]};   // floating bus: changing garbage
genvar gi;
generate for (gi = 0; gi < 4; gi = gi + 1) begin : b
    assign #(TOUT) sio_c[gi] = dut.sio_oe[gi] ? dut.sio_o[gi] : 1'bz;
    assign #(TIN)  sio_f[gi] = chip.oe && chip.o[gi] !== 1'bx ? chip.o[gi] :
                               dut.sio_oe[gi] ? dut.sio_o[gi] : junk[gi];
end endgenerate
psram_model #(.TACLK(TACLK), .TKOH(TKOH)) chip(.clk(pclk_c), .ce_n(ce_c), .sio(sio_c));

// both sides driving at the chip pins
wire [3:0] foe_c;
assign #(TOUT) foe_c = dut.sio_oe;
integer contention = 0;
always @(chip.oe or foe_c) if (chip.oe && foe_c != 4'b0000) contention = contention + 1;
// read wait cycles: SIO driven to 0000 at the chip's clock edges 8..12, then
// released (cycle 13)
integer predrive_err = 0;
always @(posedge pclk_c) begin #1;      // chip.n has counted the edge
    if (!ce_c && chip.qpi && chip.cmd == 8'heb && chip.n >= 9 && chip.n <= 14)
        if (chip.n <= 13 ? sio_c !== 4'b0000 : foe_c !== 4'b0000) predrive_err = predrive_err + 1;
end

reg init = 1, rd = 0, we = 0;
reg [22:0] addr; reg [15:0] din; reg [1:0] wtbt;
wire [15:0] dout; wire ready;
reg [6:0] rlen = 1;
wire dvalid;
psram #(.MHZ(MHZ), .CAPTURE(CAPTURE), .STOP_CLK(STOP_CLK), .MAX_BURST(BURST)) dut(.rlen(rlen), .dvalid(dvalid), .clk(clk), .init(init), .PSRAM_CLK(pclk_f), .PSRAM_SIO(sio_f),
    .PSRAM_CE(ce_f), .addr(addr), .din(din), .dout(dout), .wtbt(wtbt), .rd(rd), .we(we), .ready(ready));

localparam AW = 12;                       // bytes of the test area
reg [7:0] shadow [0:(1 << AW) - 1];
reg [(1 << AW) - 1:0] known = 0;
// burst reads: every dvalid word against the shadow memory
integer bursts = 0, bw = 0, blen;
reg [AW-1:0] ba;
reg chk_b = 0;
always @(posedge clk) if (dvalid && chk_b) begin
    if ((known[{ba[AW-1:1], 1'b0}] && dout[7:0] !== shadow[{ba[AW-1:1], 1'b0}]) ||
        (known[{ba[AW-1:1], 1'b1}] && dout[15:8] !== shadow[{ba[AW-1:1], 1'b1}])) begin
        errs = errs + 1;
        if (errs < 6) $display("%t burst read %h word %0d: got %h", $realtime, ba, bw, dout);
    end
    ba = ba + 2;
    bw = bw + 1;
end
integer i, errs = 0, rds = 0, wrs = 0, k, chk;
reg [15:0] exp, mask;
reg [AW-1:0] a;
realtime t0, tr_sum = 0;

task automatic op(input w, input [AW-1:0] ad, input [1:0] bt, input [15:0] d);
    // request: rising edge of rd/we. With SLOW every other request is made
    // without waiting for ready (the controller keeps one until it is free)
    @(posedge clk); addr <= ad; wtbt <= bt; din <= d;
    if (w) we <= 1; else rd <= 1;
    @(posedge clk); we <= 0; rd <= 0;
    @(posedge clk); @(posedge clk); #1;
    if (ready) begin $display("%t ready still high after a request", $realtime); errs = errs + 1; end
endtask

initial begin
    repeat (10) @(posedge clk); init <= 0;
    wait (ready);
    $display("MHZ=%0.1f T=%0.0f CAPTURE=%0d CE_HIGH=%0d ready at %0.1f us", MHZ_R, T, CAPTURE, dut.CEH, $realtime / 1.0e6);
    for (i = 0; i < N; i = i + 1) begin
        k = $urandom % 8;
        a = $urandom;
        if (k < 3) begin                                  // write word / byte
            wtbt = k == 0 ? 2'b11 : k == 1 ? 2'b01 : 2'b10;
            if ($urandom % 4 == 0) wtbt = 2'b00;
            din = $urandom;
            op(1, a, wtbt, din);
            if (wtbt == 2'b11) begin
                shadow[{a[AW-1:1], 1'b0}] = din[7:0]; shadow[{a[AW-1:1], 1'b1}] = din[15:8];
                known[{a[AW-1:1], 1'b0}] = 1; known[{a[AW-1:1], 1'b1}] = 1;
            end else if (wtbt == 2'b01) begin shadow[{a[AW-1:1], 1'b0}] = din[7:0]; known[{a[AW-1:1], 1'b0}] = 1; end
            else if (wtbt == 2'b10) begin shadow[{a[AW-1:1], 1'b1}] = din[15:8]; known[{a[AW-1:1], 1'b1}] = 1; end
            else begin shadow[a] = din[7:0]; known[a] = 1; end
            wrs = wrs + 1;
        end else if (BURST > 1 && k < 6) begin            // burst inside a 1 KB page
            blen = 1 + $urandom % BURST;
            a[0] = 0;
            if (a[9:1] + blen > 512) a[9:1] = 512 - blen;
            ba = a;
            bw = 0;
            @(negedge clk) chk_b = 1;     // past the dvalid of the read before
            rlen <= blen;
            op(0, a, 2'b11, 16'hxxxx);
            wait (ready); @(posedge clk); @(posedge clk);
            chk_b = 0;
            rlen <= 1;
            if (bw != blen) begin errs = errs + 1; $display("%t burst of %0d gave %0d words", $realtime, blen, bw); end
            bursts = bursts + 1;
        end else begin                                    // read word / byte
            wtbt = $urandom % 4 == 0 ? 2'b00 : 2'b11;
            op(0, a, wtbt, 16'hxxxx);
            t0 = $realtime;
            wait (ready); @(posedge clk);
            tr_sum = tr_sum + ($realtime - t0);
            if (wtbt == 2'b00) begin
                exp = {shadow[a], shadow[a]}; mask = known[a] ? 16'hffff : 0;
            end else begin
                exp = {shadow[{a[AW-1:1], 1'b1}], shadow[{a[AW-1:1], 1'b0}]};
                mask = {{8{known[{a[AW-1:1], 1'b1}]}}, {8{known[{a[AW-1:1], 1'b0}]}}};
            end
            if ((dout & mask) !== (exp & mask)) begin
                errs = errs + 1;
                if (errs < 6) $display("%t read %h wtbt %b: got %h exp %h", $realtime, a, wtbt, dout, exp);
            end
            rds = rds + 1;
        end
        if (!SLOW || i % 2) begin wait (ready); @(posedge clk); end
    end
    wait (ready); repeat (40) @(posedge clk);
    if (BURST > 1) $display("bursts %0d", bursts);
    $display("ops %0d (wr %0d rd %0d) errors %0d chip violations %0d contention %0d predrive %0d",
        N, wrs, rds, errs, chip.errs, contention, predrive_err);
    $display("read: request to ready %0.1f clocks", tr_sum / rds / T + 2.0);
    $display("%s", errs == 0 && chip.errs == 0 && contention == 0 && predrive_err == 0 ? "PASS" : "FAIL");
    $finish;
end
initial begin repeat (10) #2000000000; $display("timeout state=%0d", dut.state); $finish; end
endmodule
