// The TF-20 with its RAM in the SDRAM, while a CPU reads and writes there too, for the test program of the MiSTer core
module tb_tf20(
    input clk, input reset, input ce_16x, input rxd, output txd, input rom_wr, input [10:0] rom_addr, input [7:0] rom_data,
    input [1:0] img_mounted, input img_readonly, input [63:0] img_size, output [31:0] sd_lba [0:1], output [5:0] sd_blk_cnt [0:1], output [1:0] sd_rd, output [1:0] sd_wr,
    input [1:0] sd_ack, input [13:0] sd_buff_addr, input [7:0] sd_buff_dout, output [7:0] sd_buff_din [0:1], input sd_buff_wr, output busy);
    wire rd, wr, done; wire [15:0] addr; wire [7:0] din, dout, cpu_dout; reg [6:0] n = 0; reg [15:0] at = 0; reg [14:0] boot = 0;
    assign sd_blk_cnt[0] = 0; assign sd_blk_cnt[1] = 0;
    tf20 #(.CLK_KHZ(50000)) u(.mem_rd(rd), .mem_wr(wr), .mem_addr(addr), .mem_din(din), .mem_dout(dout), .mem_done(done), .sd_buff_addr(sd_buff_addr[8:0]), .reset(reset | ~&boot), .*);
    always @(posedge clk) begin n <= n == 80 ? 0 : n + 1; if (n == 0) at <= at + 16'd7919; if (~&boot) boot <= boot + 1; end
    wire [12:0] a; wire [15:0] d; wire ml, mh, cs, ras, cas, we, cke; wire [1:0] ba;
    memory mem(.clk(clk), .init(1'b0), .cpu_rd(n == 20 & ~at[3]), .cpu_wr(n == 20 & at[3]), .cpu_addr(at), .cpu_din(at[15:8]), .cpu_dout(cpu_dout), .fd_rd(rd), .fd_wr(wr), .fd_addr(addr), .fd_din(din), .fd_dout(dout), .fd_done(done),
        .aux_rd(n == 33), .aux_wr(1'b0), .aux_addr(at), .aux_din(8'd0), .aux_dout(), .aux_done(),
        .SDRAM_A(a), .SDRAM_DQ(d), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_nCS(cs), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_nWE(we), .SDRAM_BA(ba), .SDRAM_CKE(cke));
    reg [15:0] chip[1<<17]; reg [8:0] row; reg [15:0] q1, q2; reg v1 = 0, v2 = 0; integer age = 0, last = 0, now = 0, worst = 0; reg pend = 0;
    assign d = v2 ? q2 : 16'hzzzz;
    always @(posedge clk) begin
        v1 <= 0; v2 <= v1; q2 <= q1; now <= now + 1;
        case ({ras, cas, we})
            3'b011: row <= a[8:0];
            3'b101: begin q1 <= chip[{row, a[7:0]}]; v1 <= 1; end
            3'b100: begin if (!ml) chip[{row, a[7:0]}][7:0] <= d[7:0]; if (!mh) chip[{row, a[7:0]}][15:8] <= d[15:8]; end
            3'b001: begin if (now - last > 780 && now > 40000) $display("%0d clocks without refresh", now - last); last <= now; end
            default: ;
        endcase
        if (rd | wr) begin if (pend) $display("access before the end of the other"); pend <= 1; age <= 0; end else if (done) begin pend <= 0; if (age > worst) begin worst <= age; $display("access of %0d clocks", age); end end else age <= age + 1;
    end
endmodule
