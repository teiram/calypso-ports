// ROM download buffer: takes the bytes at the io controller's pace and hands them to the
// core's loader, one at a time.

module rom_fifo(
    input clk,
    input download,
    input wr,
    input [7:0] data,

    // the core keeps the loader until the last byte is in
    output busy,
    output reg loaded = 1'b0,
    output reg [18:0] ldr_addr,
    output reg [7:0] ldr_data,
    output reg ldr_wr = 1'b0,
    // high when idle, low while the memory is writing
    input ldr_ack
);

    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] mem [0:2047];
    reg [10:0] wp;
    reg [10:0] rp;
    reg [7:0] q;
    reg old_download;
    reg old_ack;
    reg ready;

    wire empty = wp == rp;
    assign busy = download | old_download | (~empty & ~loaded) | ldr_wr;

    always @(posedge clk) begin
        if (wr & download)
            mem[wp] <= data;
        q <= mem[rp];
    end

    always @(posedge clk) begin
        old_download <= download;
        old_ack <= ldr_ack;
        // q needs a clock after rp moves, and another after a write
        ready <= ~empty & ~ldr_wr;
        if (download & ~old_download) begin
            wp <= 11'd0;
            rp <= 11'd0;
            ldr_addr <= 19'h7ffff;
            ldr_wr <= 1'b0;
            loaded <= 1'b0;
            ready <= 1'b0;
        end else begin
            if (wr & download)
                wp <= wp + 11'd1;
            if (ldr_wr) begin
                if (ldr_ack & ~old_ack)
                    ldr_wr <= 1'b0;
            end else if (ready & ~empty & ldr_ack) begin
                ldr_data <= q;
                ldr_addr <= ldr_addr + 19'd1;
                ldr_wr <= 1'b1;
                rp <= rp + 11'd1;
                ready <= 1'b0;
            end
            if (~download & ~old_download & empty & ~ldr_wr & (ldr_addr != 19'h7ffff))
                loaded <= 1'b1;
        end
    end

endmodule
