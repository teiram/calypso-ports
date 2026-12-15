// Floppy image on the SD card for the internal SWIM drive. The track under the head
// (both sides) is loaded block by block into a buffer, the requested block first.
// GCR: the disk never stops; a sector whose block isn't in yet reads with a bad checksum.
// MFM: the encoder's fetches are acked only once their block is in (it has no such flag).
// Raw images: 400K and 800K GCR, 720K and 1.44M MFM.
// Writes: the data fields the Mac writes are decoded, and a good sector (GCR: by its
// checksum; MFM: complete, with its CRC requested) is copied into the buffer, alongside any SD transfer, and written back to
// the image at once: a track change (a format steps right after writing) then has
// little to flush.
module floppy_sd #(
    parameter CLK_HZ = 32_500_000
) (
    input clk,
    input reset,
    // block device, bytes
    input img_mounted,
    input [63:0] img_size,
    output reg sd_rd,
    output reg sd_wr,
    input sd_ack,
    output reg [31:0] sd_lba,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    // SWIM
    output insert,
    output sides,
    output mfm,
    output hd,
    output wp,
    input eject,
    input [21:0] addr,
    input slot,
    output ack,
    output [7:0] data,
    output bad,
    input wr_mode,
    input wr_stb,
    input [7:0] wr_byte,
    // MFM writes: field bytes, marks apart; hold stops the disk
    input mfm_wr_mode,
    output mfm_wr_hold,
    input mfm_wr_stb,
    input [7:0] mfm_wr_byte,
    input mfm_wr_mark,
    input mfm_wr_crc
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
    reg mounted;
    reg ejected;

    wire [2:0] size_fmt = img_size == 64'd409600 ? F_GCR_SS :
                          img_size == 64'd819200 ? F_GCR_DS :
                          img_size == 64'd737280 ? F_MFM_DD :
                          img_size == 64'd1474560 ? F_MFM_HD : F_NONE;

    always @(posedge clk) begin
        mounted <= 1'b0;
        ejected <= 1'b0;
        if (reset) begin
            fmt <= F_NONE;
            swap_cnt <= 32'd0;
        end else if (img_mounted) begin
            // straight in when the drive was empty
            fmt <= fmt == F_NONE ? size_fmt : F_NONE;
            fmt_new <= size_fmt;
            swap_cnt <= fmt == F_NONE ? 32'd0 : SWAP_DELAY;
            mounted <= 1'b1;
        end else if (eject) begin
            fmt <= F_NONE;
            swap_cnt <= 32'd0;
            ejected <= fmt != F_NONE;
        end else if (swap_cnt != 32'd0) begin
            swap_cnt <= swap_cnt - 32'd1;
            if (swap_cnt == 32'd1)
                fmt <= fmt_new;
        end
    end

    wire gcr = fmt == F_GCR_SS || fmt == F_GCR_DS;
    assign insert = fmt != F_NONE;
    assign sides = fmt == F_GCR_DS;
    assign mfm = fmt == F_MFM_DD || fmt == F_MFM_HD;
    assign hd = fmt == F_MFM_HD;
    assign wp = 1'b0;

    // ---- Track buffer: up to 36 blocks ----
    (* ramstyle = "M9K, no_rw_check", max_depth = 1024 *) reg [7:0] track_buf [0:18431];

    reg [12:0] buf_start;
    reg [5:0] buf_len;
    reg [35:0] buf_valid;
    reg [35:0] buf_dirty;
    reg buf_ok;

    wire [12:0] lba = addr[21:9];
    wire [12:0] rel = lba - buf_start;
    wire in_track = buf_ok && lba >= buf_start && rel < {7'd0, buf_len};

    // ---- Loader / write-back states ----
    localparam S_IDLE = 4'd0;
    localparam S_FIND = 4'd1;
    localparam S_REQ = 4'd2;
    localparam S_DATA = 4'd3;
    localparam S_NEXT = 4'd4;
    localparam S_WREQ = 4'd6;
    localparam S_WDATA = 4'd7;

    reg [3:0] state;

    // GCR: the disk never stops, every fetch is acked; one from a block that isn't
    // loaded yet is flagged, the encoder spoils that sector's checksum and the Mac reads
    // it again (its address field search gives up after ~1 ms of silence).
    // MFM: the encoder would make a good CRC of anything, so it waits for the block.
    reg hit;
    always @(posedge clk)
        hit <= in_track && buf_valid[rel[5:0]];
    assign ack = slot & (gcr ? insert : hit);

    // One read port, shared: the SWIM's fetch in the first clock of its slot (the
    // slot lasts 4 clocks and the SWIM samples at its end), the block being written
    // back the rest of the time (a new byte every SPI byte, there 1 or 2 clocks later).
    reg [5:0] blk;
    reg [5:0] wb_blk;
    reg [14:0] swim_addr;
    reg slot_d;
    reg swim_rd;
    reg [7:0] q;
    reg [7:0] swim_q;
    reg cyc_bad;
    reg swim_bad;
    reg [7:0] sd_q;
    wire swim_cyc = slot && !slot_d;
    wire [14:0] rd_addr = swim_cyc ? swim_addr : {wb_blk, sd_buff_addr};
    always @(posedge clk) begin
        slot_d <= slot;
        swim_rd <= swim_cyc;
        swim_addr <= {rel[5:0], addr[8:0]};
        q <= track_buf[rd_addr];
        if (swim_cyc)
            cyc_bad <= !hit;
        if (swim_rd) begin
            swim_q <= q;
            swim_bad <= cyc_bad;
        end
        else
            sd_q <= q;
    end
    assign data = swim_q;
    assign bad = swim_bad;

    // user_io takes the byte in the SPI clock domain: a register, which only changes
    // from one byte of the block to the next, never shows the SWIM's byte
    reg [7:0] sd_out;
    always @(posedge clk)
        sd_out <= swim_rd ? sd_q : q;
    assign sd_buff_din = sd_out;

    // ---- GCR data field decoder ----
    // D5 AA AD, sector, 699 nibbles (175 groups of 4, the last of 3: high bits first)
    // carrying 12 tag and 512 data bytes, 4 checksum nibbles
    function [6:0] gcr6(input [7:0] b);    // {valid, value}
        case (b)
            8'h96: gcr6 = 7'h40; 8'h97: gcr6 = 7'h41; 8'h9a: gcr6 = 7'h42; 8'h9b: gcr6 = 7'h43;
            8'h9d: gcr6 = 7'h44; 8'h9e: gcr6 = 7'h45; 8'h9f: gcr6 = 7'h46; 8'ha6: gcr6 = 7'h47;
            8'ha7: gcr6 = 7'h48; 8'hab: gcr6 = 7'h49; 8'hac: gcr6 = 7'h4a; 8'had: gcr6 = 7'h4b;
            8'hae: gcr6 = 7'h4c; 8'haf: gcr6 = 7'h4d; 8'hb2: gcr6 = 7'h4e; 8'hb3: gcr6 = 7'h4f;
            8'hb4: gcr6 = 7'h50; 8'hb5: gcr6 = 7'h51; 8'hb6: gcr6 = 7'h52; 8'hb7: gcr6 = 7'h53;
            8'hb9: gcr6 = 7'h54; 8'hba: gcr6 = 7'h55; 8'hbb: gcr6 = 7'h56; 8'hbc: gcr6 = 7'h57;
            8'hbd: gcr6 = 7'h58; 8'hbe: gcr6 = 7'h59; 8'hbf: gcr6 = 7'h5a; 8'hcb: gcr6 = 7'h5b;
            8'hcd: gcr6 = 7'h5c; 8'hce: gcr6 = 7'h5d; 8'hcf: gcr6 = 7'h5e; 8'hd3: gcr6 = 7'h5f;
            8'hd6: gcr6 = 7'h60; 8'hd7: gcr6 = 7'h61; 8'hd9: gcr6 = 7'h62; 8'hda: gcr6 = 7'h63;
            8'hdb: gcr6 = 7'h64; 8'hdc: gcr6 = 7'h65; 8'hdd: gcr6 = 7'h66; 8'hde: gcr6 = 7'h67;
            8'hdf: gcr6 = 7'h68; 8'he5: gcr6 = 7'h69; 8'he6: gcr6 = 7'h6a; 8'he7: gcr6 = 7'h6b;
            8'he9: gcr6 = 7'h6c; 8'hea: gcr6 = 7'h6d; 8'heb: gcr6 = 7'h6e; 8'hec: gcr6 = 7'h6f;
            8'hed: gcr6 = 7'h70; 8'hee: gcr6 = 7'h71; 8'hef: gcr6 = 7'h72; 8'hf2: gcr6 = 7'h73;
            8'hf3: gcr6 = 7'h74; 8'hf4: gcr6 = 7'h75; 8'hf5: gcr6 = 7'h76; 8'hf6: gcr6 = 7'h77;
            8'hf7: gcr6 = 7'h78; 8'hf9: gcr6 = 7'h79; 8'hfa: gcr6 = 7'h7a; 8'hfb: gcr6 = 7'h7b;
            8'hfc: gcr6 = 7'h7c; 8'hfd: gcr6 = 7'h7d; 8'hfe: gcr6 = 7'h7e; 8'hff: gcr6 = 7'h7f;
            default: gcr6 = 7'h00;
        endcase
    endfunction

    localparam M_HUNT = 2'd0;
    localparam M_ID = 2'd1;
    localparam M_DATA = 2'd2;

    reg [1:0] mstate;
    reg m_mark;
    reg m_id;

    localparam D_HUNT = 2'd0;
    localparam D_SECT = 2'd1;
    localparam D_DATA = 2'd2;
    localparam D_SUM = 2'd3;

    reg [1:0] dstate;
    reg [15:0] hist;
    reg [5:0] hi;
    reg [1:0] pos;
    reg [7:0] grp;
    reg [9:0] nout;
    reg [7:0] c1;
    reg [7:0] c2;
    reg [7:0] c3;
    reg c2x;
    reg c3x;
    reg sum_ok;
    reg [5:0] tgt;
    reg tgt_ok;
    reg commit;
    reg [5:0] commit_blk;

    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] stage_buf [0:511];
    reg stage_we;
    reg [8:0] stage_wa;
    reg [7:0] stage_wd;
    reg [9:0] ccnt;
    reg [7:0] stage_q;
    always @(posedge clk) begin
        if (stage_we)
            stage_buf[stage_wa] <= stage_wd;
        stage_q <= stage_buf[ccnt[8:0]];
    end

    wire [6:0] dv = gcr6(wr_byte);
    wire [5:0] v = dv[5:0];
    wire [7:0] c1r = {c1[6:0], c1[7]};
    wire [7:0] b1 = {hi[5:4], v} ^ c1r;
    wire [7:0] b2 = {hi[3:2], v} ^ c3;
    wire [7:0] b3 = {hi[1:0], v} ^ c2;

    // where the sector goes: the side under the head, from the encoder's position
    wire two_sides = fmt != F_GCR_SS;
    wire [5:0] half = two_sides ? {1'b0, buf_len[5:1]} : buf_len;
    wire [5:0] side_base = two_sides && rel[5:0] >= half ? half : 6'd0;

    // The disk waits while the last sector is being copied or the track is not the one
    // in the buffer (the old one is still going to the card): no sector is lost, and the
    // ROM polls the handshake with no limit.
    assign mfm_wr_hold = mfm && (commit || !in_track);

    // a decoded byte, tags skipped
    task put(input [7:0] b);
        begin
            if (nout >= 10'd12) begin
                stage_we <= 1'b1;
                stage_wa <= nout[8:0] - 9'd12;
                stage_wd <= b;
            end
            nout <= nout + 10'd1;
        end
    endtask

    reg commit_done;

    always @(posedge clk) begin
        stage_we <= 1'b0;
        if (reset || mounted) begin
            dstate <= D_HUNT;
            mstate <= M_HUNT;
            commit <= 1'b0;
        end else begin
            if (commit_done)
                commit <= 1'b0;

            if (mfm_wr_mode) begin
                // the sector comes from its ID when the Mac writes it too (a format),
                // else it is the one under the head
                if (mfm_wr_stb) begin
                    m_mark <= mfm_wr_mark;
                    case (mstate)
                        M_HUNT:
                            if (m_mark && !mfm_wr_mark) begin
                                nout <= 10'd0;
                                if (mfm_wr_byte == 8'hfe)
                                    mstate <= M_ID;
                                if (mfm_wr_byte == 8'hfb) begin
                                    if (!m_id) begin
                                        tgt <= rel[5:0];
                                        tgt_ok <= mfm && in_track;
                                    end
                                    nout <= 10'd12;
                                    mstate <= M_DATA;
                                end
                            end

                        // C, H, R, N
                        M_ID: begin
                            nout <= nout + 10'd1;
                            if (nout[1:0] == 2'd2) begin
                                m_id <= 1'b1;
                                tgt <= side_base + mfm_wr_byte[5:0] - 6'd1;
                                tgt_ok <= mfm && in_track && mfm_wr_byte != 8'd0 && mfm_wr_byte <= {2'd0, half};
                                mstate <= M_HUNT;
                            end
                        end

                        M_DATA:
                            if (mfm_wr_crc) begin
                                if (nout == 10'd524 && tgt_ok) begin
                                    commit <= 1'b1;
                                    commit_blk <= tgt;
                                end
                                mstate <= M_HUNT;
                            end else if (mfm_wr_mark || nout == 10'd524) begin
                                mstate <= M_HUNT;
                            end else begin
                                put(mfm_wr_byte);
                            end

                        default:
                            mstate <= M_HUNT;
                    endcase
                end
            end else begin
                mstate <= M_HUNT;
                m_mark <= 1'b0;
                m_id <= 1'b0;
            end

            if (!wr_mode) begin
                dstate <= D_HUNT;
                hist <= 16'd0;
            end else if (wr_stb) begin
                hist <= {hist[7:0], wr_byte};
                case (dstate)
                    D_HUNT:
                        // the buffer is busy until the last sector is in the track
                        if (hist == 16'hd5aa && wr_byte == 8'had) begin
                            if (!commit)
                                dstate <= D_SECT;
                        end

                    D_SECT: begin
                        tgt <= side_base + v;
                        tgt_ok <= dv[6] && gcr && in_track && {2'd0, v} < {1'b0, half};
                        pos <= 2'd0;
                        grp <= 8'd0;
                        nout <= 10'd0;
                        c1 <= 8'd0;
                        c2 <= 8'd0;
                        c3 <= 8'd0;
                        c2x <= 1'b0;
                        c3x <= 1'b0;
                        dstate <= dv[6] ? D_DATA : D_HUNT;
                    end

                    D_DATA:
                        if (!dv[6]) begin
                            dstate <= D_HUNT;
                        end else begin
                            pos <= pos + 2'd1;
                            case (pos)
                                2'd0: hi <= v;
                                2'd1: begin
                                    put(b1);
                                    c1 <= c1r;
                                    {c3x, c3} <= {1'b0, c3} + {1'b0, b1} + {8'd0, c1[7]};
                                end
                                2'd2: begin
                                    put(b2);
                                    {c2x, c2} <= {1'b0, c2} + {1'b0, b2} + {8'd0, c3x};
                                    c3x <= 1'b0;
                                    if (grp == 8'd174) begin
                                        pos <= 2'd0;
                                        sum_ok <= 1'b1;
                                        dstate <= D_SUM;
                                    end
                                end
                                2'd3: begin
                                    put(b3);
                                    c1 <= c1 + b3 + {7'd0, c2x};
                                    c2x <= 1'b0;
                                    grp <= grp + 8'd1;
                                end
                            endcase
                        end

                    D_SUM: begin
                        pos <= pos + 2'd1;
                        case (pos)
                            2'd0: sum_ok <= sum_ok && v == {c3[7:6], c2[7:6], c1[7:6]};
                            2'd1: sum_ok <= sum_ok && v == c3[5:0];
                            2'd2: sum_ok <= sum_ok && v == c2[5:0];
                            2'd3: begin
                                if (sum_ok && v == c1[5:0] && dv[6] && tgt_ok) begin
                                    commit <= 1'b1;
                                    commit_blk <= tgt;
                                end
                                dstate <= D_HUNT;
                            end
                        endcase
                        if (!dv[6]) begin
                            dstate <= D_HUNT;
                        end
                    end
                endcase
            end
        end
    end

    // ---- Loader, sector copy and write-back ----
    reg [12:0] ld_lba;
    reg [6:0] trk;
    reg [12:0] trk_start;
    reg [5:0] left;
    reg [31:0] timer;
    reg wb_ret;
    reg wb_redo;
    reg copying;
    reg cq_ok;
    reg drop;
    reg ld_skip;
    reg old_ack;

    // blocks per track (both sides)
    wire [3:0] spt = 4'd12 - {1'b0, trk[6:4]};
    wire [5:0] trk_len = fmt == F_GCR_SS ? {2'd0, spt} :
                         fmt == F_GCR_DS ? {1'b0, spt, 1'b0} :
                         fmt == F_MFM_DD ? 6'd18 : 6'd36;

    // first changed block
    reg [5:0] dirty_blk;
    integer i;
    always @(*) begin
        dirty_blk = 6'd0;
        for (i = 35; i >= 0; i = i - 1)
            if (buf_dirty[i])
                dirty_blk = i[5:0];
    end
    wire dirty = buf_dirty != 36'd0;
    wire loading = state == S_REQ || state == S_DATA;
    wire writing_back = state == S_WREQ || state == S_WDATA;

    // write port: the SD card's bytes first, the copy takes the free clocks
    // the card's bytes for a block the Mac has just written are dropped
    wire ld_we = state == S_DATA && sd_ack && sd_buff_wr && !ld_skip;
    wire cp_we = copying && cq_ok && !ld_we;
    always @(posedge clk)
        if (ld_we)
            track_buf[{blk, sd_buff_addr}] <= sd_buff_dout;
        else if (cp_we)
            track_buf[{commit_blk, ccnt[8:0]}] <= stage_q;

    always @(posedge clk) begin
        old_ack <= sd_ack;
        commit_done <= 1'b0;
        if (reset) begin
            state <= S_IDLE;
            sd_rd <= 1'b0;
            sd_wr <= 1'b0;
            buf_ok <= 1'b0;
            buf_dirty <= 36'd0;
            drop <= 1'b0;
            copying <= 1'b0;
            ld_skip <= 1'b0;
        end else begin
            // copy a decoded sector into its block at once, 2 clocks a byte (the
            // decoder waits for it, and the Mac may write the next sector 1 ms later);
            // a block the card is filling keeps the copy
            if (!copying) begin
                if (commit && !commit_done) begin
                    copying <= 1'b1;
                    ccnt <= 10'd0;
                    cq_ok <= 1'b0;
                    if (loading && blk == commit_blk)
                        ld_skip <= 1'b1;
                end
            end else if (!cq_ok) begin
                cq_ok <= 1'b1;
            end else if (cp_we) begin
                ccnt <= ccnt + 10'd1;
                cq_ok <= 1'b0;
                if (ccnt == 10'd511) begin
                    copying <= 1'b0;
                    commit_done <= 1'b1;
                    buf_valid[commit_blk] <= 1'b1;
                    buf_dirty[commit_blk] <= 1'b1;
                    // changed while it was being sent: send it again
                    if (writing_back && wb_blk == commit_blk)
                        wb_redo <= 1'b1;
                end
            end

            case (state)
                S_IDLE:
                    if (dirty) begin
                        wb_blk <= dirty_blk;
                        wb_redo <= 1'b0;
                        wb_ret <= 1'b0;
                        sd_lba <= {19'd0, buf_start + {7'd0, dirty_blk}};
                        sd_wr <= 1'b1;
                        timer <= 32'd0;
                        state <= S_WREQ;
                    end else if (copying || commit) begin
                        // the sector belongs to this track
                    end else if (drop) begin
                        drop <= 1'b0;
                        buf_ok <= 1'b0;
                    end else if (fmt != F_NONE && !in_track) begin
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

                // changes go out before more of the track comes in
                S_NEXT:
                    if (dirty) begin
                        wb_blk <= dirty_blk;
                        wb_redo <= 1'b0;
                        wb_ret <= 1'b1;
                        sd_lba <= {19'd0, buf_start + {7'd0, dirty_blk}};
                        sd_wr <= 1'b1;
                        timer <= 32'd0;
                        state <= S_WREQ;
                    end else if (!in_track || left == 6'd0) begin
                        state <= S_IDLE;
                    end else if ((copying || commit) && commit_blk == blk) begin
                        // being written: wait
                    end else if (buf_valid[blk]) begin
                        // written before it was loaded
                        blk <= blk + 6'd1 == buf_len ? 6'd0 : blk + 6'd1;
                        left <= left - 6'd1;
                    end else begin
                        sd_lba <= {19'd0, buf_start + {7'd0, blk}};
                        sd_rd <= 1'b1;
                        ld_skip <= 1'b0;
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

                S_WREQ: begin
                    timer <= timer + 32'd1;
                    if (sd_ack) begin
                        sd_wr <= 1'b0;
                        timer <= 32'd0;
                        state <= S_WDATA;
                    end else if (timer == TIMEOUT) begin
                        sd_wr <= 1'b0;
                        state <= wb_ret ? S_NEXT : S_IDLE;
                    end
                end

                S_WDATA: begin
                    timer <= timer + 32'd1;
                    if (old_ack && !sd_ack) begin
                        if (!wb_redo && !(copying && cp_we && ccnt == 10'd511 && commit_blk == wb_blk))
                            buf_dirty[wb_blk] <= 1'b0;
                        state <= wb_ret ? S_NEXT : S_IDLE;
                    end else if (timer == TIMEOUT) begin
                        state <= wb_ret ? S_NEXT : S_IDLE;
                    end
                end

                default:
                    state <= S_IDLE;
            endcase

            // an eject writes the changes back first; another image drops them
            if (ejected && buf_ok)
                drop <= 1'b1;
            if (mounted) begin
                buf_ok <= 1'b0;
                buf_dirty <= 36'd0;
                drop <= 1'b0;
                copying <= 1'b0;
                if (state == S_WREQ) begin
                    sd_wr <= 1'b0;
                    state <= S_IDLE;
                end
            end
        end
    end

endmodule
