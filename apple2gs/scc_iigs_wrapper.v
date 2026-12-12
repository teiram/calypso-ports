// Calypso: the serial ports are not implemented. Instead of the Z8530 (about 1500 LEs),
// a register pointer per channel and fixed status: transmitter empty and all sent, CTS
// and DCD on, nothing received, no interrupts.

module scc_iigs_wrapper
(
    input               clk_14m,
    input               ph0_en,
    input               ph2_en,
    input               q3_en,
    input               reset,

    input               cs,             // $C038-$C03B
    input               we,
    input       [1:0]   rs,             // [1] data/control, [0] A/B
    input       [7:0]   wdata,
    output      [7:0]   rdata,
    output              irq_n,

    output              txd_a,
    output              txd_b,
    input               rxd_a,
    input               rxd_b,
    output              rts_a,
    output              rts_b,
    input               cts_a,
    input               cts_b,
    input               dsr_a
);

assign irq_n = 1'b1;
assign txd_a = 1'b1;
assign txd_b = 1'b1;
assign rts_a = 1'b1;
assign rts_b = 1'b1;

reg [3:0] ptr_a = 4'd0;
reg [3:0] ptr_b = 4'd0;
wire [3:0] ptr = rs[0] ? ptr_a : ptr_b;

// RR0: Tx buffer empty, DCD, CTS; RR1: all sent; others 0
assign rdata = rs[1] ? 8'h00 :
               ptr == 4'd0 ? 8'h2C :
               ptr == 4'd1 ? 8'h01 : 8'h00;

always @(posedge clk_14m) begin
    if (reset) begin
        ptr_a <= 4'd0;
        ptr_b <= 4'd0;
    end else if (cs && !rs[1]) begin
        // WR0 selects the register of the next control access (point high adds 8)
        if (we && ptr == 4'd0) begin
            if (rs[0])
                ptr_a <= {wdata[5:3] == 3'b001, wdata[2:0]};
            else
                ptr_b <= {wdata[5:3] == 3'b001, wdata[2:0]};
        end else begin
            if (rs[0])
                ptr_a <= 4'd0;
            else
                ptr_b <= 4'd0;
        end
    end
end

endmodule
