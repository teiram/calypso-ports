// Model of the SDRAM: CL 2, burst length 1. It checks the minimum times, in
// clocks of 21 ns.

module sdram_chip(
    input clk,
    input [11:0] a,
    input [1:0] ba,
    input ras_n,
    input cas_n,
    input we_n,
    input [15:0] dq_in,
    input dq_oe,
    output reg [15:0] dq_out
);

    reg [15:0] mem[4194304];
    reg [11:0] row[4];
    reg [3:0] open = 4'd0;
    longint now = 0;
    longint t_active[4];
    longint t_ready[4];
    longint t_refresh = -100;
    integer errors = 0;
    reg ready = 1'b0;
    reg [15:0] q;
    reg q_valid = 1'b0;

    task check(input ok, input string what);
        if (!ok) begin
            errors <= errors + 1;
            if (errors < 10) $display("SDRAM: %s at clock %0d", what, now);
        end
    endtask

    initial for (int i = 0; i < 4; i++) begin
        t_active[i] = -100;
        t_ready[i] = -100;
    end

    always @(posedge clk) begin
        now <= now + 1;
        // Garbage when nobody drives the bus
        q_valid <= 1'b0;
        dq_out <= q_valid ? q : 16'hDEAD;
        case ({ras_n, cas_n, we_n})
            3'b011: begin
                check(!open[ba], "active with the bank open");
                check(now >= t_ready[ba], "active before the precharge ends");
                check(now - t_refresh >= 4, "active after refresh");
                check(ready, "active before the start");
                row[ba] <= a;
                open[ba] <= 1'b1;
                t_active[ba] <= now;
            end
            3'b101, 3'b100: begin
                check(open[ba], "access with the bank closed");
                check(now - t_active[ba] >= 1, "tRCD");
                check(dq_oe == ~we_n, "bus direction");
                if (we_n) begin
                    q <= mem[{ba, row[ba], a[7:0]}];
                    q_valid <= 1'b1;
                end else begin
                    mem[{ba, row[ba], a[7:0]}] <= dq_in;
                    check(!q_valid, "write while the chip drives the bus");
                end
                if (a[10]) begin
                    open[ba] <= 1'b0;
                    t_ready[ba] <= now + (we_n ? 2 : 3);
                    check(now - t_active[ba] >= 2, "tRAS");
                end
            end
            3'b001: begin
                check(open == 4'd0, "refresh with a bank open");
                for (int i = 0; i < 4; i++) check(now >= t_ready[i], "refresh before the precharge ends");
                if (ready) check(now - t_refresh < 1000, "refresh too late");
                t_refresh <= now;
            end
            3'b010: open <= 4'd0;
            3'b000: begin
                check(a == 12'h020, "mode");
                ready <= 1'b1;
            end
            default: ;
        endcase
    end

endmodule
