// Model of the W9864G6 SDRAM with checks of its times (grade 6, CAS latency 2)
`timescale 1ps/1ps
module sdram_model (
    input clk, cke, ncs, nras, ncas, nwe, input [1:0] ba, input [11:0] a, input [1:0] dqm, inout [15:0] dq, input dq_driven, output int errors);
    parameter tRCD = 18000, tRP = 18000, tRAS = 42000, tRC = 60000, tRRD = 12000, tRFC = 60000, tAC = 6000, tOH = 2500, tHZ = 6000, tLZ = 1000;
    reg [15:0] mem[0:4194303];
    reg open[4]; reg [11:0] row[4]; longint t_act[4], t_pre[4], t_wr[4], t_ref = -1000000, t_any = -1000000, last_ref = 0; int refs = 0; longint max_ref = 0;
    reg ap[4]; longint now; int clk_n = 0; int wr_clk[4];
    reg [15:0] out; reg oe = 0; reg [15:0] p1, p2; reg v1 = 0, v2 = 0; reg [1:0] m1, m2;
    reg [15:0] col;
    assign dq = oe ? out : 16'hzzzz;
    task bad(string s); begin errors++; if (errors < 12) $display("%0t SDRAM: %s bank %0d", $time, s, ba); end endtask
    initial begin errors = 0; for (int i = 0; i < 4; i++) begin open[i] = 0; t_act[i] = -1000000; t_pre[i] = -1000000; t_wr[i] = -1000000; wr_clk[i] = -10; end end
    // the data after the edge: from tAC to the next edge + tOH, the bus is driven from tLZ to tHZ
    always @(posedge clk) begin
        clk_n++; now = $time;
        out <= #(tOH) 16'hxxxx;
        if (v1) begin oe <= #(tLZ) 1'b1; out <= #(tAC) p1; end
        else oe <= #(tHZ) 1'b0;
        v2 = v1; v1 = 0;
        if (cke && !ncs) case ({nras, ncas, nwe})
            3'b011: begin
                if (open[ba]) bad("ACT with the bank open");
                if (now - t_pre[ba] < tRP) bad("tRP"); if (now - t_act[ba] < tRC) bad("tRC"); if (now - t_any < tRRD) bad("tRRD"); if (now - t_ref < tRFC) bad("tRFC");
                open[ba] = 1; row[ba] = a; t_act[ba] = now; t_any = now; end
            3'b101, 3'b100: begin
                if (!open[ba]) bad("access with the bank closed"); if (now - t_act[ba] < tRCD) bad("tRCD");
                if (nwe) begin v1 = 1; p1 = mem[{ba, row[ba], a[7:0]}]; if (dqm != 0) bad("DQM in a read"); if (a[10]) begin open[ba] = 0; t_pre[ba] = now + 10000; if (t_pre[ba] - t_act[ba] < tRAS) t_pre[ba] = t_act[ba] + tRAS; end end
                else begin
                    if (oe) bad("write with the chip driving"); if (^dq === 1'bx) bad("write of unknown data");
                    if (!dqm[0]) mem[{ba, row[ba], a[7:0]}][7:0] = dq[7:0]; if (!dqm[1]) mem[{ba, row[ba], a[7:0]}][15:8] = dq[15:8];
                    if (a[10]) begin open[ba] = 0; t_pre[ba] = now + 2*10000; end end end
            3'b010: for (int i = 0; i < 4; i++) if (a[10] || ba == i) begin open[i] = 0; t_pre[i] = now; end
            3'b001: begin
                for (int i = 0; i < 4; i++) if (open[i] || now - t_pre[i] < tRP) bad($sformatf("refresh with %0d not closed, now", i));
                if (now - t_ref < tRFC) bad("tRFC"); if (refs > 12 && now - last_ref > max_ref) max_ref = now - last_ref; last_ref = now; t_ref = now; refs++; end
            3'b000: if (a != 12'h220) bad("mode");
            default: ;
        endcase
    end
    wire both = dq_driven && oe;
    always @(posedge both) bad("two drivers in the bus");
endmodule
