`timescale 1ps/1ps
// SDRAM with CL2 and bursts of 8 for reads, single writes. Checks the times of a -7 part in ps.
module sdram_model (
    input clk,
    inout [15:0] dq,
    input [11:0] a,
    input [1:0] dqm,
    input [1:0] ba,
    input cs_n,
    input ras_n,
    input cas_n,
    input we_n
);
reg [15:0] mem[0:(1<<22)-1];
reg open[4];
reg [11:0] row[4];
time t_act[4];
time t_pre[4];
time t_wr[4];
time t_ref = 0;
time t_ref_max = 0;
integer errs = 0;
integer refs = 0;
reg mode_ok = 0;
reg rd = 0;
reg [1:0] rb;
reg [7:0] rc;
reg rap;
integer rn;
reg wap[4];
reg [16:0] p1 = 0;
reg [16:0] p2 = 0;
reg [1:0] dqm1 = 3;
reg [16:0] q = 0;
integer i;
initial for (i = 0; i < 4; i = i + 1) begin open[i] = 0; t_act[i] = 0; t_pre[i] = 0; t_wr[i] = 0; wap[i] = 0; end
assign dq = q[16] ? q[15:0] : 16'bz;
task err(input [255:0] s);
    begin errs = errs + 1; if (errs < 10) $display("SDRAM error at %0t: %0s", $time, s); end
endtask
always @(posedge clk) begin
    for (i = 0; i < 4; i = i + 1) if (wap[i] && $time - t_wr[i] >= 14000) begin wap[i] = 0; open[i] = 0; t_pre[i] = $time; end
    // data two clocks after the command
    q <= #2700 17'h0ffff;
    p1 = 0;
    if (rd) begin
        p1 = {1'b1, mem[{rb, row[rb], rc}]};
        rc[2:0] = rc[2:0] + 1;
        rn = rn + 1;
        if (rn == 8) begin rd = 0; if (rap) begin open[rb] = 0; t_pre[rb] = $time; end end
    end
    if (!cs_n) case ({ras_n, cas_n, we_n})
        3'b011: begin
            if (open[ba]) err("active, open");
            if ($time - t_pre[ba] < 20000) err("tRP");
            if ($time - t_act[ba] < 63000) err("tRC");
            if ($time - t_ref < 63000) err("tRFC");
            open[ba] = 1; row[ba] = a; t_act[ba] = $time;
        end
        3'b101: begin
            if (!open[ba]) err("read, closed");
            if ($time - t_act[ba] < 20000) err("tRCD read");
            if (!mode_ok) err("no mode");
            rd = 1; rb = ba; rc = a[7:0]; rap = a[10]; rn = 0;
            p1 = {1'b1, mem[{rb, row[rb], rc}]}; rc[2:0] = rc[2:0] + 1; rn = 1;
        end
        3'b100: begin
            if (!open[ba]) err("write, closed");
            if ($time - t_act[ba] < 20000) err("tRCD write");
            if (rd || q[16] || p2[16]) err("bus conflict");
            if (^dq === 1'bx) err("write x");
            if (!dqm[0]) mem[{ba, row[ba], a[7:0]}][7:0] = dq[7:0];
            if (!dqm[1]) mem[{ba, row[ba], a[7:0]}][15:8] = dq[15:8];
            t_wr[ba] = $time; if (a[10]) wap[ba] = 1;
        end
        3'b010: begin
            if (rd && (a[10] || ba == rb)) begin rd = 0; p1 = 0; end
            for (i = 0; i < 4; i = i + 1) if (a[10] || i == ba) begin
                if (open[i] && $time - t_act[i] < 42000) err("tRAS");
                open[i] = 0; t_pre[i] = $time;
            end
        end
        3'b001: begin
            for (i = 0; i < 4; i = i + 1) if (open[i] || $time - t_pre[i] < 20000) err("refresh");
            if (mode_ok && $time - t_ref > t_ref_max) t_ref_max = $time - t_ref;
            t_ref = $time; refs = refs + 1;
        end
        3'b000: mode_ok = a == 12'h223;
        default: ;
    endcase
    // p1 was read in this clock, it leaves one later (CL2)
    if (p2[16]) q <= #5400 dqm1 != 0 ? {1'b1, 16'hxxxx} : p2;
    p2 = p1;
    dqm1 = dqm;
end
endmodule
