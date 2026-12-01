// Track-resident disk buffer: the current track (10 x 512 bytes) in BRAM, filled
// over the user_io sd_* block interface, so the 32 us/byte stream never waits on
// SD latency. CPU writes land in the BRAM and each committed sector is written
// back to the image straight away; a track change flushes dirty sectors first.
//
// user_io: sd_rd/sd_wr with sd_lba stable, sd_ack frames the 512-byte transfer.
// Reads: byte 511 strobes after &sd_buff_addr, so capture runs until sd_ack falls.
// Writes: sd_din is a registered BRAM read of sd_buff_addr; sd_wr is held until
// sd_ack rises (as amstrad-cpc u765).

module track_buf (
    input clk,
    input reset,

    input active,                   // motor on and a mounted drive selected
    input [6:0] ltrk,               // side*35 + cyl
    input mount_clr,                // new image: drop buffer and dirty sectors

    // read stream (floppy_ctrl)
    input [9:0] rd_ptr,
    input [3:0] rd_sec,
    output reg [7:0] byte_q,
    output buf_ok,

    // write port (floppy_ctrl)
    input wr_en,
    input [3:0] wr_sec,
    input [8:0] wr_off,
    input [7:0] wr_data,
    input wr_commit,
    input [3:0] wr_commit_sec,
    output flushing,

    // user_io block interface
    output reg [31:0] sd_lba,
    output reg sd_rd,
    output reg sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_dout,
    input sd_dout_strobe,
    output reg [7:0] sd_din
);

    localparam S_IDLE = 3'd0;
    localparam S_FL_NEXT = 3'd1;
    localparam S_FL_XFER = 3'd2;
    localparam S_FL_WAIT = 3'd3;
    localparam S_FILL_REQ = 3'd4;
    localparam S_FILL_XFER = 3'd5;

    // 1K-deep slices: 5 M9K per copy instead of 8 bit-slices of an 8K-deep array
    (* ramstyle = "M9K, no_rw_check", max_depth = 1024 *) reg [7:0] mem [0:5119];

    reg [2:0] state;
    reg [3:0] sec_cnt;
    reg [6:0] fill_ltrk;            // track being filled
    reg [6:0] res_ltrk;             // track held in the BRAM
    reg [9:0] dirty;
    reg buf_valid;
    reg blk_done;

    wire filling = (state == S_FILL_REQ) | (state == S_FILL_XFER);

    // valid during a same-track flush too: the BRAM is not touched by it.
    // buf_valid is cleared when a fill starts (stale track bug, §13).
    assign buf_ok = buf_valid & (res_ltrk == ltrk) & ~filling;
    assign flushing = (state == S_FL_XFER) | (state == S_FL_WAIT);

    wire [11:0] fill_lba = fill_ltrk * 4'd10 + {8'd0, sec_cnt};
    wire [11:0] flush_lba = res_ltrk * 4'd10 + {8'd0, sec_cnt};

    // a commit in this very clock must be flushed before any refill retargets res_ltrk
    wire dirty_pend = (|dirty) | wr_commit;

    always @(posedge clk) begin
        if (reset) begin
            state <= S_IDLE;
            sec_cnt <= 4'd0;
            fill_ltrk <= 7'h7F;
            res_ltrk <= 7'h7F;
            dirty <= 10'd0;
            buf_valid <= 1'b0;
            sd_lba <= 32'd0;
            sd_rd <= 1'b0;
            sd_wr <= 1'b0;
            blk_done <= 1'b0;
        end else if (mount_clr) begin
            state <= S_IDLE;
            buf_valid <= 1'b0;
            dirty <= 10'd0;
            sd_rd <= 1'b0;
            sd_wr <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (active & ~sd_ack & ((ltrk != res_ltrk) | ~buf_valid)) begin
                        if (dirty_pend) begin
                            sec_cnt <= 4'd0;
                            state <= S_FL_NEXT;
                        end else begin
                            fill_ltrk <= ltrk;
                            res_ltrk <= ltrk;
                            buf_valid <= 1'b0;
                            sec_cnt <= 4'd0;
                            state <= S_FILL_REQ;
                        end
                    end else if (dirty_pend & ~sd_ack) begin
                        sec_cnt <= 4'd0;
                        state <= S_FL_NEXT;
                    end
                end

                S_FL_NEXT: begin
                    if (dirty[sec_cnt]) begin
                        sd_lba <= {20'd0, flush_lba};
                        sd_wr <= 1'b1;
                        // cleared on issue: a rewrite during the transfer re-queues it
                        dirty[sec_cnt] <= 1'b0;
                        state <= S_FL_XFER;
                    end else if (sec_cnt == 4'd9) begin
                        sec_cnt <= 4'd0;
                        state <= S_IDLE;
                    end else begin
                        sec_cnt <= sec_cnt + 4'd1;
                    end
                end

                S_FL_XFER: begin
                    if (sd_ack) begin
                        sd_wr <= 1'b0;
                        state <= S_FL_WAIT;
                    end
                end

                S_FL_WAIT: begin
                    if (~sd_ack) state <= S_FL_NEXT;
                end

                S_FILL_REQ: begin
                    if (ltrk != fill_ltrk) begin
                        fill_ltrk <= ltrk;
                        res_ltrk <= ltrk;
                        buf_valid <= 1'b0;
                        sec_cnt <= 4'd0;
                    end else begin
                        sd_lba <= {20'd0, fill_lba};
                        sd_rd <= 1'b1;
                        blk_done <= 1'b0;
                        state <= S_FILL_XFER;
                    end
                end

                S_FILL_XFER: begin
                    if (&sd_buff_addr) begin
                        sd_rd <= 1'b0;
                        blk_done <= 1'b1;
                    end
                    if (blk_done & ~sd_ack) begin
                        if (sec_cnt == 4'd9) begin
                            buf_valid <= 1'b1;
                            state <= S_IDLE;
                        end else begin
                            sec_cnt <= sec_cnt + 4'd1;
                            state <= S_FILL_REQ;
                        end
                    end
                end

                default: state <= S_IDLE;
            endcase

            // set wins over a clear in the same clock
            if (wr_commit) dirty[wr_commit_sec] <= 1'b1;
        end
    end

    wire fill_we = sd_dout_strobe & sd_ack & (state == S_FILL_XFER);
    wire [9:0] field_off = rd_ptr - 10'd35;

    always @(posedge clk) begin
        if (wr_en) mem[{wr_sec, wr_off}] <= wr_data;
        else if (fill_we) mem[{sec_cnt, sd_buff_addr}] <= sd_dout;

        byte_q <= mem[{rd_sec, field_off[8:0]}];
        sd_din <= mem[{sec_cnt, sd_buff_addr}];
    end

endmodule
