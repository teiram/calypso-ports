// The genuine C64 KERNAL (kernal.bin) on a 6502 at 1 MHz runs LOAD, SAVE, OPEN and
// CHRIN against iec_device. The firmware is a model that looks at the messages every
// POLL_US. prog.bin is the test program.
`timescale 1ns/1ns
module tb;
parameter POLL_US = 3000;
reg clk = 0; always #62 clk = ~clk;
reg reset = 1;
reg cpu_run = 0; initial #60_000_000 cpu_run = 1;    // the computer takes its time to start
reg [2:0] div = 0; always @(posedge clk) div <= div + 1'd1;
wire en = (div == 0);

wire [23:0] a; wire [7:0] dout; reg [7:0] din; wire rw;
T65 cpu(.Mode(2'b00), .BCD_en(1'b1), .Res_n(cpu_run), .Enable(en), .Clk(clk), .Rdy(1'b1), .Abort_n(1'b1), .IRQ_n(1'b1), .NMI_n(1'b1), .SO_n(1'b1), .DI(din), .R_W_n(rw), .A(a), .DO(dout));
reg [7:0] ram[65536]; reg [7:0] rom[8192];
reg [7:0] pra = 7; reg [7:0] tb_hi = 8'hff; reg [16:0] tb_cnt = 0; reg tb_run = 0, tb_flag = 0;
wire dev_clk, dev_data;
wire atn = ~pra[3], cclk = ~pra[4], cdata = ~pra[5];
always @(*) begin
    din = ram[a[15:0]];
    if (a[15:13] == 3'b111) din = rom[a[12:0]];
    if (a[15:0] == 16'hfffc) din = 8'h00;
    if (a[15:0] == 16'hfffd) din = 8'hc0;
    if (a[15:0] == 16'hdd00) din = {cdata & dev_data, cclk & dev_clk, pra[5:0]};
    if (a[15:0] == 16'hdc0d) din = {6'd0, tb_flag, 1'b0};
end
integer t = 1, gets = 0, bad = 0; string got = "", stat = "";
reg [7:0] ra, rx, ry, rp;
always @(posedge clk) if (en && !reset) begin
    if (tb_run) begin if (tb_cnt == 0) begin tb_flag <= 1; tb_run <= 0; end else tb_cnt <= tb_cnt - 1; end
    if (rw && a[15:0] == 16'hdc0d) tb_flag <= 0;
    if (!rw) begin
        if (a[15:12] != 4'hd && a[15:13] != 3'b111) ram[a[15:0]] <= dout;
        case (a[15:0])
            16'hdd00: pra <= dout;
            16'hdc07: tb_hi <= dout;
            16'hdc0f: if (dout[0]) begin tb_run <= 1; tb_cnt <= {1'b0, tb_hi, 8'hff}; end
            16'hde00: ra <= dout;
            16'hde01: rx <= dout;
            16'hde02: ry <= dout;
            16'hde06: rp <= dout;
            16'hde04: stat = {stat, string'(dout)};
            16'hde05: begin if (dout !== content(gets)) bad = bad + 1; gets = gets + 1; end
            16'hde08: begin $display("T%0d at %0d ms: carry %0d A=%02x end=%02x%02x ST=%02x", t, $time/1000000, rp[0], ra, ry, rx, dout); t = t + 1; end
            16'hde07: finish;
        endcase
    end
end

reg rx_start = 0, rx_strobe = 0; reg [7:0] rx_data = 0; wire [7:0] tx_data; wire tx_strobe;
// With BOUNCE the rising edges of CLK and DATA toggle for 300 ns
parameter BOUNCE = 0;
reg [2:0] bc = 0, bd = 0; reg lc = 1, ld = 1;
always @(posedge clk) begin lc <= cclk; ld <= cdata; if (cclk && !lc) bc <= 3; else if (bc != 0) bc <= bc - 1'd1; if (cdata && !ld) bd <= 3; else if (bd != 0) bd <= bd - 1'd1; end
wire nclk = BOUNCE ? cclk & ~bc[0] : cclk;
wire ndata = BOUNCE ? cdata & ~bd[0] : cdata;

iec_device #(.CLK_HZ(8_000_000)) dut(.clk(clk), .reset(reset), .atn_i(atn), .clk_i(nclk), .data_i(ndata), .srq_i(1'b1), .srq_o(), .clk_o(dev_clk), .data_o(dev_data), .tx_data(tx_data), .tx_strobe(tx_strobe), .rx_start(rx_start), .rx_strobe(rx_strobe), .rx_data(rx_data));

// The firmware is the code of mist-firmware (cbmdos.c) through fw_dpi.c
import "DPI-C" function void fw_init();
import "DPI-C" function void fw_message(input int t, input int v);
import "DPI-C" function void fw_poll();
import "DPI-C" function int fw_next();          // next byte for the core, +256 in the first one
import "DPI-C" function int fw_file(input int i); // contents of the file TEST
import "DPI-C" function int fw_image(input int i);

reg [7:0] q[$]; always @(posedge tx_strobe) q.push_back(tx_data);
reg [7:0] ty; integer b;
initial begin
    $readmemh("kernal.hex", rom); $readmemh("prog.hex", ram, 16'hc000);
    fw_init(); repeat (100) @(posedge clk); reset = 0;
    forever begin
        #(POLL_US * 1000);
        while (q.size() >= 2) begin ty = q.pop_front(); fw_message(32'(ty), 32'(q.pop_front())); end
        fw_poll();
        b = fw_next();
        while (b >= 0) begin
            @(posedge clk); rx_data <= b[7:0]; rx_start <= b[8]; rx_strobe <= 1;
            @(posedge clk); rx_strobe <= 0; rx_start <= 0; repeat (4) @(posedge clk);
            b = fw_next();
        end
    end
end
function [7:0] content(input integer i); content = 8'(fw_file(i)); endfunction
task finish; integer k, e, f; begin
    e = 0; for (k = 2; k < fw_file(-1); k = k + 1) if (ram[16'h3000 + k - 2] !== content(k)) e = e + 1;
    $display("LOAD: %0d wrong bytes of %0d", e, fw_file(-1) - 2);
    $display("Status: %s", stat);
    $display("Byte by byte: %0d read, %0d wrong", gets, bad);
    e = 0; for (k = 0; k < 256; k = k + 1) if (ram[16'h4000 + k] !== 8'(fw_image(91392 + k))) e = e + 1;
    $display("U1: %0d wrong bytes of 256", e);
    f = $fopen("dir.prg", "wb"); for (k = 16'h801; k < 16'hc00; k = k + 1) $fwrite(f, "%c", ram[k]); $fclose(f);
    $finish;
end endtask
initial for (integer j = 0; j < 512; j = j + 1) ram[16'h2000 + j] = 8'(j * 5 + 3);
initial begin repeat (12_000) #1_000_000; $display("TIMEOUT pc=%04x state=%0d t=%0d", a[15:0], dut.state, t); $finish; end
endmodule
