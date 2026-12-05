`timescale 1ps/1ps
// psram_qpi + psram_tester against psram_model. Clocks: clk = 1296 MHz / K,
// clk_cap = clk delayed by p * 96.45 ps (PLL phase steps emulated).
// Board: TOUT from the FPGA registers to the chip pins (clock and data
// alike), TIN from the chip pins to the capture register.
module tb_mt;
parameter integer K = 12;
parameter real TOUT = 2500.0, TIN = 1500.0, TACLK = 5500.0, TKOH = 1500.0;
parameter integer GAP = 3, BL = 1, OFFSET = 0, CHANGE = 0, INJ = 0, PDRV = 1;
reg [5:0] s_gap = GAP; reg signed [7:0] s_off = OFFSET; reg s_recal = 0;
real T = 1.0e6 / 1296.0 * K, STEP = 1.0e6 / 1296.0 / 8.0;
reg clk = 0, clk_cap = 0;
integer p = 0;
always begin #(T / 2) clk = ~clk; end
always @(clk) clk_cap <= #(p * STEP) clk;

wire [3:0] sio_f, sio_c;
wire ce_f, ce_c, pclk_c;
assign #(TOUT) ce_c = ce_f;
assign #(TOUT) pclk_c = ~clk;
reg [3:0] junk = 4'b0101;
always #137 junk = ~junk ^ {junk[2:0], junk[3]};   // X or floating bus: changing garbage
genvar gi;
generate for (gi = 0; gi < 4; gi = gi + 1) begin : b
    assign #(TOUT) sio_c[gi] = dut.sio_oe[gi] ? dut.sio_o[gi] : 1'bz;
    assign #(TIN)  sio_f[gi] = chip.oe && chip.o[gi] !== 1'bx ? chip.o[gi] : junk[gi];
end endgenerate

psram_model #(.TACLK(TACLK), .TKOH(TKOH)) chip(.clk(pclk_c), .ce_n(ce_c), .sio(sio_c));
// bus contention at the chip pins: both sides driving
wire [3:0] foe_c;
assign #(TOUT) foe_c = dut.sio_oe;
integer contention = 0;
realtime t_cont = 0;
always @(chip.oe or foe_c) if (chip.oe && foe_c != 4'b0000) begin
    contention = contention + 1;
    if (contention < 5) $display("%t contention", $realtime);
end

reg rst = 1;
wire ready, idle, req, we, take, wnext, rvalid;
wire [21:0] waddr; wire [15:0] wdata, rdata;
wire [5:0] gap; wire [1:0] lat; wire [1:0] csel; wire [4:0] bl;
psram_qpi dut(.clk(clk), .clk_cap(clk_cap), .rst(rst), .PSRAM_SIO(sio_f), .PSRAM_CE(ce_f),
    .gap(gap), .lat(lat), .csel(csel), .bl(bl), .pdrv(PDRV[1:0]), .ready(ready), .req(req), .we(we), .waddr(waddr),
    .take(take), .wdata(wdata), .wnext(wnext), .rdata(rdata), .rvalid(rvalid), .idle(idle));

wire step_req; reg step_ack = 0;
always @(step_req) if (step_req != step_ack) begin
    repeat (12) @(posedge clk);
    p = (p + 1) % (8 * K);
    step_ack = step_req;
end

wire eye_we; wire [9:0] eye_addr; wire [1:0] eye_data;
reg [1:0] eye [0:1023];
always @(posedge clk) if (eye_we) eye[eye_addr] <= eye_data;
wire [2:0] cal_st; wire [9:0] npts, eye_start, eye_len, cap_pt;
wire [31:0] passes, errors, last_errors; wire [15:0] badbits;
psram_tester #(.AW(12)) tst(.clk(clk), .rst(rst), .k(K[4:0]),
    .s_gap(s_gap), .s_bl(BL[4:0]), .s_offset(s_off), .s_recal(s_recal), .s_restart(1'b0),
    .ready(ready), .idle(idle), .req(req), .we(we), .waddr(waddr), .take(take), .wdata(wdata), .wnext(wnext),
    .rdata(rdata), .rvalid(rvalid), .gap(gap), .lat(lat), .csel(csel), .bl(bl),
    .step_req(step_req), .step_ack(step_ack), .eye_we(eye_we), .eye_addr(eye_addr), .eye_data(eye_data),
    .cal_st(cal_st), .npts(npts), .eye_start(eye_start), .eye_len(eye_len), .cap_pt(cap_pt),
    .test_rd(test_rd), .progress(), .passes(passes), .errors(errors), .last_errors(last_errors), .badbits(badbits),
    .have_err(have_err), .first_addr(first_addr), .first_exp(first_exp), .first_got(first_got), .first_pass(first_pass));
wire test_rd, have_err; wire [21:0] first_addr; wire [15:0] first_exp, first_got; wire [31:0] first_pass;

// INJ: corrupt word 0xCC once the second pass has written it
initial if (INJ) begin
    wait (passes == 1); wait (test_rd == 0); wait (test_rd == 1);
    chip.mem[23'h198] = ~chip.mem[23'h198];
end

integer i, l; reg [8*600:1] line;
initial begin
    repeat (10) @(posedge clk); rst = 0;
    wait (cal_st == 2 || cal_st == 3);
    for (l = 0; l < 4; l = l + 1) begin
        line = "";
        for (i = 0; i < 8 * K; i = i + 1)
            line = {line, eye[l * 8 * K + i] == 1 ? "#" : eye[l * 8 * K + i] == 2 ? "+" : "."};
        $display("lat%0d %0s", l, line);
    end
    $display("K=%0d T=%0.0f cal_st=%0d eye %0d..%0d (%0.2f ns) cap %0d = %0.2f ns", K, T, cal_st, eye_start,
        eye_start + eye_len - 1, eye_len * STEP / 1000.0, cap_pt, cap_pt * STEP / 1000.0);
    if (cal_st == 2) begin
        wait (passes == 2);
        $display("passes=%0d errors=%0d badbits=%h chip violations=%0d contention=%0d", passes, errors, badbits, chip.errs, contention);
        if (INJ) begin
            wait (passes == 3);
            $display("first %h pass %0d exp %h got %h errors %0d", first_addr, first_pass,
                first_exp, first_got, errors);
        end
        if (CHANGE) begin
            s_off = 8'sd20; s_gap = 6'd5;
            wait (cal_st == 4); wait (cal_st == 2);
            $display("offset +20: cap %0d (%0.2f ns) lat=%0d p=%0d gap=%0d", cap_pt, cap_pt * STEP / 1000.0, lat, p, gap);
            wait (passes == 1);
            $display("passes=%0d errors=%0d", passes, errors);
            s_recal = 1; wait (cal_st == 1); wait (cal_st == 2);
            $display("recal: eye %0d..%0d cap %0d p=%0d", eye_start, eye_start + eye_len - 1, cap_pt, p);
            wait (passes == 1);
            $display("passes=%0d errors=%0d", passes, errors);
        end
    end
    $finish;
end
initial begin #200000000000; $display("timeout cal_st=%0d st=%0d dut.state=%0d gcnt=%0d gap=%0d req=%b n=%0d cnt=%0d last=%0d", cal_st, tst.st, dut.state, dut.gcnt, gap, req, tst.n, dut.cnt, dut.last); $finish; end
endmodule
