// Floppy image on the SD card, read only, for the internal SWIM drive. The track under
// the head (both sides) is loaded block by block into a buffer, the requested block
// first; the encoder's fetches are acked only once their block is in.
// Raw images: 400K and 800K GCR, 720K and 1.44M MFM.
module floppy_sd #(
    parameter CLK_HZ = 32_500_000
) (
    input clk,
    input reset,
    // block device, bytes
    input img_mounted,
    input [63:0] img_size,
    output reg sd_rd,
    input sd_ack,
    output reg [31:0] sd_lba,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    input sd_buff_wr,
    // SWIM
    output insert,
    output sides,
    output mfm,
    output hd,
    input eject,
    input [21:0] addr,
    input slot,
    output ack,
    output reg [7:0] data
);
    localparam F_NONE = 3'd0;
    localparam F_GCR_SS = 3'd1;
    localparam F_GCR_DS = 3'd2;
    localparam F_MFM_DD = 3'd3;
    localparam F_MFM_HD = 3'd4;

    // a new disk stays out this long, so the Mac sees the old one go
    localparam [31:0] SWAP_DELAY = CLK_HZ * 2;
    localparam [31:0] TIMEOUT = CLK_HZ * 2;

    // ---- Disk ----
    reg [2:0] fmt;
    reg [2:0] fmt_new;
    reg [31:0] swap_cnt;
    reg changed;

    wire [2:0] size_fmt = img_size == 64'd409600 ? F_GCR_SS :
                          img_size == 64'd819200 ? F_GCR_DS :
                          img_size == 64'd737280 ? F_MFM_DD :
                          img_size == 64'd1474560 ? F_MFM_HD : F_NONE;

    always @(posedge clk) begin
        changed <= 1'b0;
        if (reset) begin
            fmt <= F_NONE;
            swap_cnt <= 32'd0;
        end else if (img_mounted) begin
            // straight in when the drive was empty
            fmt <= fmt == F_NONE ? size_fmt : F_NONE;
            fmt_new <= size_fmt;
            swap_cnt <= fmt == F_NONE ? 32'd0 : SWAP_DELAY;
            changed <= 1'b1;
        end else if (eject) begin
            fmt <= F_NONE;
            swap_cnt <= 32'd0;
            changed <= fmt != F_NONE;
        end else if (swap_cnt != 32'd0) begin
            swap_cnt <= swap_cnt - 32'd1;
            if (swap_cnt == 32'd1)
                fmt <= fmt_new;
        end
    end

    assign insert = fmt != F_NONE;
    assign sides = fmt == F_GCR_DS;
    assign mfm = fmt == F_MFM_DD || fmt == F_MFM_HD;
    assign hd = fmt == F_MFM_HD;

    // ---- Track buffer: up to 36 blocks ----
    (* ramstyle = "M9K, no_rw_check", max_depth = 1024 *) reg [7:0] track_buf [0:18431];

    reg [12:0] buf_start;
    reg [5:0] buf_len;
    reg [35:0] buf_valid;
    reg buf_ok;

    wire [12:0] lba = addr[21:9];
    wire [12:0] rel = lba - buf_start;
    wire in_track = buf_ok && lba >= buf_start && rel < {7'd0, buf_len};

    reg hit;
    always @(posedge clk)
        hit <= in_track && buf_valid[rel[5:0]];
    assign ack = slot & hit;

    // the slot lasts 4 clocks and the SWIM samples at its end
    reg [14:0] rd_addr;
    always @(posedge clk) begin
        rd_addr <= {rel[5:0], addr[8:0]};
        data <= track_buf[rd_addr];
    end

    // ---- Loader ----
    localparam S_IDLE = 3'd0;
    localparam S_FIND = 3'd1;
    localparam S_REQ = 3'd2;
    localparam S_DATA = 3'd3;
    localparam S_NEXT = 3'd4;

    reg [2:0] state;
    reg [12:0] ld_lba;
    reg [6:0] trk;
    reg [12:0] trk_start;
    reg [5:0] blk;
    reg [5:0] left;
    reg [31:0] timer;
    reg old_ack;

    // blocks per track (both sides)
    wire [3:0] spt = 4'd12 - {1'b0, trk[6:4]};
    wire [5:0] trk_len = fmt == F_GCR_SS ? {2'd0, spt} :
                         fmt == F_GCR_DS ? {1'b0, spt, 1'b0} :
                         fmt == F_MFM_DD ? 6'd18 : 6'd36;

    always @(posedge clk)
        if (state == S_DATA && sd_ack && sd_buff_wr)
            track_buf[{blk, sd_buff_addr}] <= sd_buff_dout;

    always @(posedge clk) begin
        old_ack <= sd_ack;
        if (reset) begin
            state <= S_IDLE;
            sd_rd <= 1'b0;
            buf_ok <= 1'b0;
        end else begin
            case (state)
                S_IDLE:
                    if (fmt != F_NONE && !in_track) begin
                        buf_ok <= 1'b0;
                        ld_lba <= lba;
                        trk <= 7'd0;
                        trk_start <= 13'd0;
                        state <= S_FIND;
                    end

                // walk the tracks up to the one holding the block
                S_FIND:
                    if (fmt == F_NONE) begin
                        state <= S_IDLE;
                    end else if (trk == 7'd80) begin
                        // past the end: wait for another block
                        if (lba != ld_lba)
                            state <= S_IDLE;
                    end else if (ld_lba < trk_start + {7'd0, trk_len}) begin
                        buf_start <= trk_start;
                        buf_len <= trk_len;
                        buf_valid <= 36'd0;
                        buf_ok <= 1'b1;
                        blk <= ld_lba[5:0] - trk_start[5:0];
                        left <= trk_len;
                        state <= S_NEXT;
                    end else begin
                        trk_start <= trk_start + {7'd0, trk_len};
                        trk <= trk + 7'd1;
                    end

                // the head moved, or the disk changed: start again
                S_NEXT:
                    if (!in_track || left == 6'd0) begin
                        state <= S_IDLE;
                    end else begin
                        sd_lba <= {19'd0, buf_start + {7'd0, blk}};
                        sd_rd <= 1'b1;
                        timer <= 32'd0;
                        state <= S_REQ;
                    end

                S_REQ: begin
                    timer <= timer + 32'd1;
                    if (sd_ack) begin
                        sd_rd <= 1'b0;
                        timer <= 32'd0;
                        state <= S_DATA;
                    end else if (timer == TIMEOUT) begin
                        sd_rd <= 1'b0;
                        state <= S_NEXT;
                    end
                end

                S_DATA: begin
                    timer <= timer + 32'd1;
                    if (old_ack && !sd_ack) begin
                        buf_valid[blk] <= 1'b1;
                        blk <= blk + 6'd1 == buf_len ? 6'd0 : blk + 6'd1;
                        left <= left - 6'd1;
                        state <= S_NEXT;
                    end else if (timer == TIMEOUT) begin
                        state <= S_NEXT;
                    end
                end

                default:
                    state <= S_IDLE;
            endcase

            // a new disk, or an eject, empties the buffer
            if (changed)
                buf_ok <= 1'b0;
        end
    end

endmodule
