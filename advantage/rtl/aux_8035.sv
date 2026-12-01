// Northstar Advantage auxiliary processor: 8035 (T48 core) running the 2 KB
// keyboard/disk firmware.
//   ctrl[0] -> P2.4, ctrl[1] -> T1, ctrl[2] -> INT, ctrl[4] = /IO RES
//   T0 = sector pulse latch, MOVX write -> status 2
//   P2.2/P2.3 low pulses set/reset the sector mark, P2.1 low = motors on,
//   P2.0 = KB INT, P2.7 low = keyboard strobe (column on P1.3:0), P1 = rows
// 4 MHz xtal enable, en_clk_i from xtal3_o as in the stock t8048 system.

module aux_8035 (
    input clk,
    input reset,

    input [7:0] ctrl,

    input rom_wr,
    input [10:0] rom_waddr,
    input [7:0] rom_wdata,

    input hole,
    input [7:0] rows_n,
    output reg [3:0] kbd_col,

    output reg [7:0] status2,
    output reg mark,
    output motors_on,
    output kb_int,
    output reg alive
);

    // 4 MHz xtal enable
    reg [3:0] cnt;
    reg cen4;

    always @(posedge clk) begin
        cen4 <= 1'b0;
        if (cnt == 4'd11) begin
            cnt <= 4'd0;
            cen4 <= 1'b1;
        end else begin
            cnt <= cnt + 4'd1;
        end
    end

    // program ROM (downloaded) and data RAM
    (* ramstyle = "M9K" *) reg [7:0] arom [0:2047];
    reg [7:0] pmem_q;
    wire [11:0] pmem_addr;

    always @(posedge clk) begin
        if (rom_wr) arom[rom_waddr] <= rom_wdata;
        pmem_q <= arom[pmem_addr[10:0]];
    end

    (* ramstyle = "M9K" *) reg [7:0] dmem [0:255];
    reg [7:0] dmem_q;
    wire [7:0] dmem_addr;
    wire [7:0] dmem_do;
    wire dmem_we;

    always @(posedge clk) begin
        if (dmem_we) dmem[dmem_addr] <= dmem_do;
        dmem_q <= dmem[dmem_addr];
    end

    // t48 reset_i is active low (res_active_c = 0): ctrl[4] = 1 runs the 8035
    wire core_reset = ~reset & ctrl[4];

    wire [7:0] p1_o;
    wire [7:0] p2_o;
    wire [7:0] db_o;
    wire wr_n;
    wire xtal3;

    reg wr_n_d;
    reg p22_d;
    reg p23_d;
    reg p27_d;

    // T0 latch: set by the hole edge, cleared by the firmware's P2.2 strobe, so
    // each hole is seen by exactly one timer ISR tick. With a raw 2 ms pulse a
    // main-loop R6 read-modify-write race made the 8035 count a hole twice and
    // lose sector sync (doc/disk_protocol_findings.md §23).
    reg hole_d;
    reg t0_q;

    always @(posedge clk) begin
        hole_d <= hole;
        if (!core_reset) t0_q <= 1'b0;
        else if (hole & ~hole_d) t0_q <= 1'b1;
        else if (!p2_o[2] && p22_d) t0_q <= 1'b0;
    end

    t48_core core(
        .xtal_i(clk),
        .xtal_en_i(cen4),
        .reset_i(core_reset),

        .t0_i(t0_q),
        .t0_o(),
        .t0_dir_o(),
        .int_n_i(ctrl[2]),
        .ea_i(1'b0),
        .t1_i(ctrl[1]),

        .rd_n_o(),
        .psen_n_o(),
        .wr_n_o(wr_n),
        .ale_o(),
        .prog_n_o(),

        .db_i(8'hFF),
        .db_o(db_o),
        .db_dir_o(),

        .p2_i({p2_o[7:5], ctrl[0], p2_o[3:0]}),
        .p2_o(p2_o),
        .p2l_low_imp_o(),
        .p2h_low_imp_o(),
        .p1_i(rows_n),
        .p1_o(p1_o),
        .p1_low_imp_o(),

        .clk_i(clk),
        .en_clk_i(xtal3),
        .xtal3_o(xtal3),

        .dmem_addr_o(dmem_addr),
        .dmem_we_o(dmem_we),
        .dmem_data_i(dmem_q),
        .dmem_data_o(dmem_do),

        .pmem_addr_o(pmem_addr),
        .pmem_data_i(pmem_q)
    );

    always @(posedge clk) begin
        if (!core_reset) alive <= 1'b0;
        else if (wr_n && !wr_n_d) alive <= 1'b1;

        wr_n_d <= wr_n;
        p22_d <= p2_o[2];
        p23_d <= p2_o[3];
        p27_d <= p2_o[7];

        if (reset) begin
            status2 <= 8'h0E;
            mark <= 1'b1;
            kbd_col <= 4'd0;
        end else begin
            if (wr_n && !wr_n_d) status2 <= db_o;
            if (!p2_o[2] && p22_d) mark <= 1'b1;
            if (!p2_o[3] && p23_d) mark <= 1'b0;
            if (!p2_o[7] && p27_d) kbd_col <= p1_o[3:0];
        end
    end

    assign motors_on = alive & ~p2_o[1];
    assign kb_int = alive & p2_o[0];

endmodule
