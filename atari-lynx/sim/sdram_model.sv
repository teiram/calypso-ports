// Behavioural SDRAM (4 banks x 4096 x 256 x 16, CL2, BL1) with protocol checks in clocks of
// 64 MHz. A command registered by the controller at edge k is sampled at k+1; read data is on
// the bus for edge k+3, as with SDRAM_CLK 2 ns ahead on the board.
module sdram_model (
    input clk,
    inout [15:0] dq,
    input [11:0] a,
    input [1:0] ba,
    input dqml,
    input dqmh,
    input ncs,
    input nras,
    input ncas,
    input nwe,
    output int errors,
    output int refreshes
);
    reg [15:0] mem [0:(1<<22)-1] /* verilator public */;
    reg [15:0] dq_out;
    reg dq_oe = 1'b0;
    reg [15:0] rd_data;
    reg rd = 1'b0;
    assign dq = dq_oe ? dq_out : 16'hzzzz;

    reg [3:0] is_open = 4'd0;
    reg [11:0] row [0:3];
    int t = 0;
    int t_act [0:3];
    int t_pre [0:3];
    int t_wr [0:3];
    int t_ref = -100;
    int t_rfwin = 0;
    int rf_in_win = 0;
    reg mode_set = 1'b0;

    initial begin
        for (int i = 0; i < 4; i++) begin
            t_act[i] = -100;
            t_pre[i] = -100;
            t_wr[i] = -100;
        end
    end

    task err(input string msg);
        errors <= errors + 1;
        if (errors < 20) $display("SDRAM ERROR t=%0d: %s", t, msg);
    endtask

    always @(posedge clk) begin
        t <= t + 1;
        rd <= 1'b0;
        dq_oe <= rd;
        dq_out <= rd_data;

        // 4096 refreshes every 64 ms, checked over 1 ms (64)
        if (mode_set) begin
            t_rfwin <= t_rfwin + 1;
            if (t_rfwin == 64000) begin
                if (rf_in_win < 60) err("refresh rate");
                t_rfwin <= 0;
                rf_in_win <= 0;
            end
        end

        case ({ncs, nras, ncas, nwe})
            4'b0011: begin // ACTIVE
                if (!mode_set) err("ACTIVE before LOAD MODE");
                if (is_open[ba]) err("ACTIVE on open bank");
                if (t - t_pre[ba] < 1) err("tRP");
                if (t - t_act[ba] < 4) err("tRC");
                if (t - t_ref < 4) err("tRFC");
                is_open[ba] <= 1'b1;
                row[ba] <= a;
                t_act[ba] <= t;
            end
            4'b0101: begin // READ
                if (!is_open[ba]) err("READ on closed bank");
                if (a[10]) err("auto precharge breaks tRAS");
                if (dqml | dqmh) err("DQM on read");
                rd <= 1'b1;
                rd_data <= mem[{ba, row[ba], a[7:0]}];
            end
            4'b0100: begin // WRITE
                if (!is_open[ba]) err("WRITE on closed bank");
                if (a[10]) err("auto precharge breaks tRAS");
                if (dq_oe) err("bus contention");
                if (!dqml) mem[{ba, row[ba], a[7:0]}][7:0] <= dq[7:0];
                if (!dqmh) mem[{ba, row[ba], a[7:0]}][15:8] <= dq[15:8];
                t_wr[ba] <= t;
            end
            4'b0010: begin // PRECHARGE
                for (int i = 0; i < 4; i++) begin
                    if (a[10] || ba == i[1:0]) begin
                        if (is_open[i] && t - t_act[i] < 3) err("tRAS");
                        if (t - t_wr[i] < 2) err("tWR");
                        is_open[i] <= 1'b0;
                        t_pre[i] <= t;
                    end
                end
            end
            4'b0001: begin // REFRESH
                if (is_open != 4'd0) err("REFRESH with open bank");
                if (t - t_ref < 4) err("tRFC");
                for (int i = 0; i < 4; i++) begin
                    if (t - t_pre[i] < 1) err("tRP before refresh");
                end
                t_ref <= t;
                rf_in_win <= rf_in_win + 1;
                refreshes <= refreshes + 1;
            end
            4'b0000: begin // LOAD MODE
                if (a != 12'b00_1_00_010_0_000) err("mode");
                mode_set <= 1'b1;
            end
            default: ;
        endcase
    end
endmodule
