//============================================================================
//  QBert program ROM (40 KB) in the powerpack PSRAM (common/psram/psram.sv)
//
//  - Download: every ioctl write in the program ROM range becomes a byte
//    write (one ioctl_wr every few hundred ns; a write takes ~160 ns).
//  - CPU: a read starts as soon as the board puts out a new ROM address
//    (rd_addr, registered at ALE time), before the read strobe; ready is high
//    when dout holds the byte of rd_addr. The board feeds it to the 8088
//    READY input, so a fetch waits if the byte is not there yet.
//  - Check: after the download the whole ROM is read back and its byte sum
//    compared with the one of the downloaded bytes (chk_done, chk_bad); the
//    CPU should be held in reset until chk_done.
//  - clk: the PSRAM clock (core_clk, 100 MHz); rd_addr and the ioctl signals
//    come from clk_sys (50 MHz), same PLL.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//============================================================================

module qbert_prgrom (
    input             clk,
    input             init,

    output            PSRAM_CLK,
    inout       [3:0] PSRAM_SIO,
    output            PSRAM_CE,

    input             dl,               // program ROM download in progress
    input             dl_wr,
    input      [15:0] dl_addr,
    input       [7:0] dl_data,

    input      [15:0] rd_addr,
    output reg  [7:0] dout,
    output            ready,

    // check: sum of the downloaded bytes against a read-back of the whole ROM
    output reg        chk_done = 1'b0,
    output reg        chk_bad = 1'b0
);

localparam [15:0] ROM_LAST = 16'h9FFF;

reg         p_rd = 1'b0;
reg         p_we = 1'b0;
reg  [22:0] p_addr;
reg   [7:0] p_din;
wire [15:0] p_dout;
wire        p_ready;

// PSRAM_CLK stops between reads: always on, it gives static bands on VGA (100 MHz against the
// 800 points per line of the monitor)
psram #(.MHZ(100), .STOP_CLK(1)) psram (
    .clk(clk),
    .init(init),

    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),

    .addr(p_addr),
    .din({8'h00, p_din}),
    .dout(p_dout),
    .wtbt(2'b00),
    .rd(p_rd),
    .we(p_we),
    .ready(p_ready)
);

reg         dl_wr_d = 1'b0;
reg         wpend = 1'b0;           // a download write waiting for the controller
reg  [15:0] w_addr;
reg   [7:0] w_data;
reg  [15:0] cur;                    // address of dout
reg         valid = 1'b0;
reg   [1:0] st = 2'd0;
reg         op_rd;
reg         dl_d = 1'b0;
reg         vf = 1'b0;              // read-back in progress
reg  [15:0] v_addr;
reg  [23:0] sum_w;
reg  [23:0] sum_r;

assign ready = valid && cur == rd_addr;

always @(posedge clk) begin
    p_rd    <= 1'b0;
    p_we    <= 1'b0;
    dl_wr_d <= dl_wr;
    dl_d    <= dl;
    if (dl) valid <= 1'b0;
    if (dl && !dl_d) begin
        sum_w    <= 24'd0;
        chk_done <= 1'b0;
        chk_bad  <= 1'b0;
    end
    if (dl && dl_wr && !dl_wr_d) begin
        wpend  <= 1'b1;
        w_addr <= dl_addr;
        w_data <= dl_data;
        if (dl_addr <= ROM_LAST) sum_w <= sum_w + dl_data;
    end
    if (!dl && dl_d) begin
        vf     <= 1'b1;
        v_addr <= 16'd0;
        sum_r  <= 24'd0;
    end
    if (init) begin
        st    <= 2'd0;
        valid <= 1'b0;
        wpend <= 1'b0;
    end else case (st)
    2'd0: if (p_ready) begin
        if (wpend) begin
            if (!(dl && dl_wr && !dl_wr_d)) wpend <= 1'b0;
            p_addr <= {7'd0, w_addr};
            p_din  <= w_data;
            p_we   <= 1'b1;
            op_rd  <= 1'b0;
            st     <= 2'd1;
        end else if (vf && !dl && dl_d == dl) begin
            p_addr <= {7'd0, v_addr};
            p_rd   <= 1'b1;
            op_rd  <= 1'b1;
            st     <= 2'd1;
        end else if (!dl && !vf && !(valid && cur == rd_addr)) begin
            p_addr <= {7'd0, rd_addr};
            cur    <= rd_addr;
            valid  <= 1'b0;
            p_rd   <= 1'b1;
            op_rd  <= 1'b1;
            st     <= 2'd1;
        end
    end
    2'd1: if (!p_ready && !p_rd && !p_we) st <= 2'd2;       // taken
    2'd2: if (p_ready) begin
        if (op_rd && !dl && vf) begin
            sum_r  <= sum_r + p_dout[7:0];
            v_addr <= v_addr + 16'd1;
            if (v_addr == ROM_LAST) begin
                vf       <= 1'b0;
                chk_done <= 1'b1;
                chk_bad  <= sum_r + p_dout[7:0] != sum_w;
            end
        end else if (op_rd && !dl) begin
            dout  <= p_dout[7:0];
            valid <= 1'b1;
        end
        st <= 2'd0;
    end
    default: st <= 2'd0;
    endcase
end

endmodule
