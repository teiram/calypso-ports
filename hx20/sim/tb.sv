// The machine with a model of the SDRAM, for Verilator. CE_INC makes the CPUs faster than the real
// ones, to simulate less clocks for each of their cycles.
module tb #(parameter CE_INC = 32'h0c9539b9) (
    input clk, input init, input reset, input rom_download, input option_download, input ioctl_wr, input [24:0] ioctl_addr, input [7:0] ioctl_dout,
    input [10:0] ps2_key, input release_keys, input [2:0] country, input expansion_ram, input [63:0] rtc, input tape_micro, input tape_rewind,
    input tf20_on, input ext_on, input ext_wide, input [3:0] img_mounted, input [63:0] img_size, output [31:0] sd_lba, output [3:0] sd_rd, output [3:0] sd_wr, input sd_ack,
    input [8:0] sd_buff_addr, input [7:0] sd_buff_dout, output [7:0] sd_buff_din, input sd_buff_wr,
    output hs, output vs, output hb, output vb, output [7:0] r, output [7:0] g, output [7:0] b, output piezo, output tape_running, output floppy_busy, output e_ce, output [15:0] pc0, output [15:0] pc1);
    wire [12:0] a; wire [15:0] d; wire ml, mh, cs, ras, cas, we, cke; wire [1:0] ba;
    machine #(.CE_INC(CE_INC)) m(.tape_line(1'b0), .line_in(1'b0), .tape_back(1'b0), .tape_forward(1'b0), .tape_sound(),
        .SDRAM_A(a), .SDRAM_DQ(d), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_nCS(cs), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_nWE(we), .SDRAM_BA(ba), .SDRAM_CKE(cke), .*);
    assign e_ce = m.e_ce; assign pc0 = m.cpu0.pc_dbg; assign pc1 = m.cpu1.pc_dbg;
    // CAS latency 2; the content is random at the start
    reg [15:0] chip[1<<18]; reg [9:0] row; reg open = 0; reg [15:0] q1, q2; reg v1 = 0, v2 = 0; integer busy = 0, last = 0, now = 0, i;
    initial for (i = 0; i < 262144; i = i + 1) chip[i] = 16'(i * 40503 + 12345);
    assign d = v2 ? q2 : 16'hzzzz;
    always @(posedge clk) begin
        now <= now + 1; v1 <= 0; v2 <= v1; q2 <= q1; if (busy != 0) busy <= busy - 1;
        case ({ras, cas, we})
            3'b011: begin if (open || busy != 0) $display("SDRAM: ACTIVE too early"); row <= a[9:0]; open <= 1; end
            3'b101: begin if (!open) $display("SDRAM: READ without row"); q1 <= chip[{row, a[7:0]}]; v1 <= 1; open <= 0; busy <= 3; end
            3'b100: begin if (!open) $display("SDRAM: WRITE without row"); if (!ml) chip[{row, a[7:0]}][7:0] <= d[7:0]; if (!mh) chip[{row, a[7:0]}][15:8] <= d[15:8]; open <= 0; busy <= 3; end
            3'b001: begin if (open || busy != 0) $display("SDRAM: REFRESH too early"); if (now - last > 780 && now > 15000) $display("SDRAM: %0d clocks without refresh", now - last); last <= now; busy <= 3; end
            default: ;
        endcase
    end
    // the data of a read has to be there when the CPU stores it
    integer age = 99;
    always @(posedge clk) begin
        if (m.bus_start && m.rw0 && m.ext_sel) age <= 0; else if (m.memory.state == 5 && m.memory.for_cpu && !m.memory.writing) age <= 99; else if (age < 90) age <= age + 1;
        if (m.cpu_ce && m.ce_phase == 2 && age < 90) $display("late data for the CPU");
    end
endmodule
