// Position in the SDRAM frame (12 clocks of 100 MHz, 3 of 25 MHz) and the clock
// enable of the CPU. The edges of 25 MHz are at pos 1, 5 and 9, the CPU uses the last.

module frame_gen #(
    parameter [15:0] SKIP = 16'd2621    // 65536 * (1 - 8 / 8.3333): 8 MHz
) (
    input clk,                  // 100 MHz
    input clk_vera,             // 25 MHz, in phase

    output reg [3:0] pos,
    output clk50_en,            // edges of clk that are also of 50 MHz
    output cpu_en,              // for clk_vera
    output reg idle_next,       // the CPU has no access in the next frame
    output reg idle             // nor in this one
);

    reg toggle = 1'b0;
    reg [1:0] third = 2'd0;
    reg [15:0] skip_cnt = 16'd0;

    assign cpu_en = (third == 2'd2) && !idle_next;

    always @(posedge clk_vera) begin
        toggle <= ~toggle;
        third <= (third == 2'd2) ? 2'd0 : third + 2'd1;
        if (third == 2'd0) {idle_next, skip_cnt} <= {1'b0, skip_cnt} + {1'b0, SKIP};
        if (third == 2'd2) idle <= idle_next;
    end

    reg [1:0] toggle_r = 2'b00;
    always @(posedge clk) begin
        toggle_r <= {toggle_r[0], toggle};
        if (toggle_r[1] != toggle_r[0]) pos <= {third, 2'b00};
        else pos <= (pos == 4'd11) ? 4'd0 : pos + 4'd1;
    end

    assign clk50_en = pos[0];

endmodule
