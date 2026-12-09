// Behavioural SDRAM (4 banks x 4096 x 256 x 16, CL2, BL8 reads, single writes) with
// protocol checks. Commands are sampled on the controller's clock edge; read data is
// driven CL-1 edges later so that the controller samples it CL+1 edges after the command.
module sdram_model (
    input clk,
    inout [15:0] dq,
    input [11:0] a,
    input [1:0] ba,
    input ncs,
    input nras,
    input ncas,
    input nwe
);
    reg [15:0] mem [0:(1<<22)-1];
    reg [15:0] dq_out;
    reg dq_oe = 1'b0;
    assign dq = dq_oe ? dq_out : 16'hzzzz;

    reg open [0:3];
    reg [11:0] row [0:3];
    integer t = 0;
    integer t_act [0:3];
    integer t_pre [0:3];
    integer t_ref = -100;
    integer errors = 0;
    integer i;

    // pending read burst
    integer rd_start = -1;
    reg [21:0] rd_base;
    reg mode_set = 1'b0;

    initial begin
        for (i = 0; i < 4; i = i + 1) begin
            open[i] = 0;
            t_act[i] = -100;
            t_pre[i] = -100;
        end
    end

    task err(input [8*48-1:0] msg);
        begin
            errors = errors + 1;
            if (errors < 20) $display("SDRAM ERROR t=%0d: %0s", t, msg);
        end
    endtask

    wire [3:0] cmd = {ncs, nras, ncas, nwe};

    always @(posedge clk) begin
        t <= t + 1;
        // data out for a running burst: word k appears CL-1 = 1 edge after READ + k
        if (rd_start >= 0 && t >= rd_start + 1 && t < rd_start + 9) begin
            dq_oe <= 1'b1;
            dq_out <= mem[{rd_base[21:3], rd_base[2:0] + 3'(t - rd_start - 1)}];
        end else begin
            dq_oe <= 1'b0;
            dq_out <= 16'hxxxx;
        end

        case (cmd)
            4'b0011: begin // ACTIVE
                if (!mode_set) err("ACTIVE before LOAD MODE");
                if (open[ba]) err("ACTIVE on open bank");
                if (t - t_pre[ba] < 2) err("tRP");
                if (t - t_ref < 7) err("tRFC");
                open[ba] = 1;
                row[ba] = a;
                t_act[ba] = t;
            end
            4'b0101: begin // READ
                if (!open[ba]) err("READ on closed bank");
                if (t - t_act[ba] < 2) err("tRCD read");
                if (a[10]) err("unexpected auto precharge on read");
                rd_base = {ba, row[ba], a[7:0]};
                rd_start = t;
            end
            4'b0100: begin // WRITE
                if (!open[ba]) err("WRITE on closed bank");
                if (t - t_act[ba] < 2) err("tRCD write");
                if (rd_start >= 0 && t < rd_start + 10) err("WRITE during read burst");
                mem[{ba, row[ba], a[7:0]}] = dq;
                if (a[10]) begin
                    open[ba] = 0;
                    t_pre[ba] = t + 3; // tWR + auto precharge
                end
            end
            4'b0010: begin // PRECHARGE
                if (rd_start >= 0 && t < rd_start + 8) err("PRECHARGE truncates burst");
                for (i = 0; i < 4; i = i + 1) begin
                    if (a[10] || ba == i) begin
                        open[i] = 0;
                        t_pre[i] = t;
                    end
                end
            end
            4'b0001: begin // REFRESH
                for (i = 0; i < 4; i = i + 1) begin
                    if (open[i]) err("REFRESH with open bank");
                    if (t - t_pre[i] < 2) err("tRP before refresh");
                end
                if (t - t_ref < 7) err("tRFC");
                t_ref = t;
            end
            4'b0000: begin // LOAD MODE
                if (a != 12'b00_1_00_010_0_011) err("mode");
                mode_set = 1'b1;
            end
            default: ;
        endcase
    end
endmodule
