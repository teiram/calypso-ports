// Slow RAM ($E0/$E1, 128 KB) in the PSRAM, with the video port served from line buffers,
// and the 64 KB sound sample RAM.
//
// CPU: a read waits (stall) until the byte is in a one-byte register; writes are posted
// (one at a time) and also update that register.
// Video: the VGC expects a byte one pixel after it sets the address, like a block RAM.
// During each line the bytes the VGC can read two lines later are fetched into a line
// buffer: the SCB, its palette and the SHR pixels, and the Apple II text and hires rows
// of both pages in both banks. CPU writes that hit a buffer are copied into it, so it
// holds what the slow RAM holds when the VGC reads it.
// Sound: the DOC asks for a byte ~1 us before it takes it and goes first (after a GLU
// write, which the real DOC would see); the GLU has a one-byte cache and waits for it
// (snd_glu_ready). Short bursts keep the DOC in time.
// PSRAM: slow RAM at 00000-1ffff, sample RAM at 20000-2ffff.
// clk_mem = 4 x clk_vid = 8 x clk_sys, from the same PLL with aligned edges.

module slowram_psram #(
    parameter MHZ = 115
) (
    input clk_mem,
    input clk_sys,
    input clk_vid,
    input ce_pix,
    input init,
    input reset,

    // CPU, clk_sys
    input phi2,
    input [16:0] cpu_addr,
    input [7:0] cpu_din,
    output [7:0] cpu_dout,
    input cpu_cs,
    input cpu_we,
    output cpu_stall,

    // sound sample RAM, clk_sys
    input snd_doc_rd,
    input [15:0] snd_doc_addr,
    output [7:0] snd_doc_q,
    input [15:0] snd_glu_addr,
    input snd_glu_wr,
    input [7:0] snd_glu_din,
    output [7:0] snd_glu_q,
    output snd_glu_ready,

    // VGC, clk_vid
    input [16:0] vid_addr,
    output reg [7:0] vid_data,
    input [9:0] vid_h,
    input [8:0] vid_v,
    input shrg,

    output PSRAM_CLK,
    inout [3:0] PSRAM_SIO,
    output PSRAM_CE
);

    localparam HTOTAL = 10'd911;
    // from here on the VGC reads the next line's SCB and palette
    localparam H_NEXT = HTOTAL - 10'd6;
    localparam BURST = 8;

    // line buffer (1 KB per line): Apple II rows at 000-1ff ({bank, hires, page2, offset}),
    // SHR pixels, palette and SCB above
    localparam [9:0] LB_PIX = 10'h200;
    localparam [9:0] LB_PAL = 10'h2a0;
    localparam [9:0] LB_SCB = 10'h2c0;
    localparam [9:0] LB_NONE = 10'h3ff;

    // Apple II row offset in a 128-byte block: 0, 40 or 80
    function automatic [6:0] off40(input [7:0] y);
        case (y[7:6])
            2'd0: off40 = 7'd0;
            2'd1: off40 = 7'd40;
            default: off40 = 7'd80;
        endcase
    endfunction

    // VGC row: 0 above the display (vgc.v apple_ii_y_clamped)
    function automatic [7:0] row_y(input [8:0] v);
        row_y = v[8] ? v[7:0] : 8'd0;
    endfunction

    // start of the row of window w = {bank, hires, page2}
    function automatic [16:0] ii_base(input [2:0] w, input [7:0] y);
        ii_base = w[1] ?
            {w[2], 1'b0, w[0], ~w[0], y[2:0], y[5:3], off40(y)} :
            {w[2], 4'b0, w[0], ~w[0], y[5:3], off40(y)};
    endfunction

    // line buffer index of an Apple II row byte: {hit, 0, bank, hires, page2, offset}
    function automatic [10:0] ii_index(input [16:0] a, input [7:0] y);
        reg [7:0] d;
        reg text1;
        reg text2;
        reg hgr1;
        reg hgr2;
        begin
            d = {1'b0, a[6:0]} - {1'b0, off40(y)};
            text1 = a[15:10] == 6'b000001 && a[9:7] == y[5:3];
            text2 = a[15:10] == 6'b000010 && a[9:7] == y[5:3];
            hgr1 = a[15:13] == 3'b001 && a[12:10] == y[2:0] && a[9:7] == y[5:3];
            hgr2 = a[15:13] == 3'b010 && a[12:10] == y[2:0] && a[9:7] == y[5:3];
            ii_index = {(text1 | text2 | hgr1 | hgr2) && d[7:6] == 2'b00, 1'b0,
                a[16], hgr1 | hgr2, text2 | hgr2, d[5:0]};
        end
    endfunction

    function automatic [15:0] pix_base(input [7:0] y);
        pix_base = 16'h2000 + {1'b0, y, 7'd0} + {3'd0, y, 5'd0};
    endfunction

    // line buffer index of an SHR byte in one of its places (0 SCB, 1 palette, 2 pixels):
    // {hit, index}. Pixel rows 200 and up overlap the SCBs and palettes, so a byte can be
    // in more than one place.
    // pb: pix_base of the line
    function automatic [10:0] shr_index(input [1:0] part, input [16:0] a, input [15:0] pb,
            input [3:0] pal, input [15:0] scb);
        reg [15:0] pd;
        begin
            pd = a[15:0] - pb;
            case (part)
                2'd0: shr_index = {a[16] && a[15:0] == scb, LB_SCB};
                2'd1: shr_index = {a[16] && a[15:9] == 7'h4f && a[8:5] == pal,
                    LB_PAL + {5'd0, a[4:0]}};
                default: shr_index = {a[16] && pd < 16'd160, LB_PIX + {2'd0, pd[7:0]}};
            endcase
        end
    endfunction

    ///////////////////////////////////////////////////////////////////
    // video read side (clk_vid)

    reg cur_buf = 1'b0;
    reg pf_tgl = 1'b0;
    reg [8:0] pf_v = 9'd0;
    reg [15:0] rd_pix_base = 16'h2000;

    // V runs up to 511 and starts again at 250 (NTSC) or 200 (PAL): the first line is
    // learnt at each wrap
    reg [8:0] v_first = 9'd250;
    reg [8:0] v_last = 9'd0;
    wire [8:0] v_next1 = vid_v == 9'd511 ? v_first : vid_v + 9'd1;
    wire [8:0] v_next2 = v_next1 == 9'd511 ? v_first : v_next1 + 9'd1;

    // at the last pixel of line V the buffer of the next line becomes current and the
    // other one is fetched for the line after it
    always @(posedge clk_vid) begin
        if (ce_pix) begin
            rd_pix_base <= pix_base(vid_v[7:0]);
            v_last <= vid_v;
            if (v_last == 9'd511 && vid_v != 9'd511)
                v_first <= vid_v;
            if (vid_h == HTOTAL) begin
                cur_buf <= ~cur_buf;
                pf_v <= v_next2;
                pf_tgl <= ~pf_tgl;
            end
        end
    end

    wire rd_buf = vid_h >= H_NEXT ? ~cur_buf : cur_buf;
    wire [15:0] rd_pix_d = vid_addr[15:0] - rd_pix_base;
    wire [10:0] rd_ii = ii_index(vid_addr, row_y(vid_v));
    wire [9:0] rd_index =
        shrg ? (~vid_addr[16] ? LB_NONE :
                vid_h < H_NEXT && rd_pix_d < 16'd160 ? LB_PIX + {2'd0, rd_pix_d[7:0]} :
                vid_addr[15:8] == 8'h9d ? LB_SCB :
                vid_addr[15:9] == 7'h4f ? LB_PAL + {5'd0, vid_addr[4:0]} :
                LB_NONE) :
        rd_ii[10] ? rd_ii[9:0] : LB_NONE;

    (* ramstyle = "M9K" *) reg [7:0] lbuf [0:2047];
    reg lb_we = 1'b0;
    reg [10:0] lb_wa;
    reg [7:0] lb_wd;

    always @(posedge clk_mem) begin
        if (lb_we)
            lbuf[lb_wa] <= lb_wd;
    end

    always @(posedge clk_vid) begin
        if (ce_pix)
            vid_data <= lbuf[{rd_buf, rd_index}];
    end

    ///////////////////////////////////////////////////////////////////
    // CPU side (clk_sys)

    reg [16:0] last_addr;
    reg [7:0] last_data;
    reg last_valid = 1'b0;

    reg rd_req = 1'b0;
    reg rd_busy = 1'b0;
    reg rd_stale = 1'b0;
    reg [16:0] rd_addr;
    reg wr_req = 1'b0;
    reg wr_busy = 1'b0;
    reg [16:0] wr_addr;
    reg [7:0] wr_data;

    // from clk_mem
    reg rd_ack = 1'b0;
    reg [7:0] rd_q;
    reg wr_ack = 1'b0;

    wire hit = last_valid && last_addr == cpu_addr;
    assign cpu_stall = cpu_cs & (cpu_we ? wr_busy : ~hit);
    assign cpu_dout = last_data;

    // the address of a CPU cycle has settled one clock after phi2
    reg phi2_d = 1'b0;
    reg cyc_ok = 1'b0;

    always @(posedge clk_sys) begin
        phi2_d <= phi2;
        if (phi2)
            cyc_ok <= 1'b0;
        else if (phi2_d)
            cyc_ok <= 1'b1;

        if (wr_busy && wr_ack == wr_req)
            wr_busy <= 1'b0;

        // A read can start before the cycle turns out to be a write (the CPU's WE comes from
        // its microcode RAM, the HDD DMA raises it mid-cycle): it must not overwrite the byte
        // written meanwhile.
        if (rd_busy && rd_ack == rd_req) begin
            rd_busy <= 1'b0;
            if (!rd_stale) begin
                last_addr <= rd_addr;
                last_data <= rd_q;
                last_valid <= 1'b1;
            end
        end else if (cpu_cs & ~cpu_we & ~hit & cyc_ok & ~rd_busy) begin
            rd_addr <= cpu_addr;
            rd_req <= ~rd_req;
            rd_busy <= 1'b1;
            rd_stale <= 1'b0;
        end

        // writes commit at the end of the cycle, like the fast RAM ones
        if (phi2 & cpu_cs & cpu_we & ~wr_busy) begin
            wr_addr <= cpu_addr;
            wr_data <= cpu_din;
            wr_req <= ~wr_req;
            wr_busy <= 1'b1;
            rd_stale <= 1'b1;
            last_addr <= cpu_addr;
            last_data <= cpu_din;
            last_valid <= 1'b1;
        end

        if (reset)
            last_valid <= 1'b0;
    end

    ///////////////////////////////////////////////////////////////////
    // sound side (clk_sys)

    reg doc_req = 1'b0;
    reg [15:0] doc_addr;
    reg [15:0] g_addr;
    reg [7:0] g_data;
    reg g_valid = 1'b0;
    reg g_rd_req = 1'b0;
    reg g_rd_busy = 1'b0;
    reg g_stale = 1'b0;
    reg [15:0] g_rd_addr;
    reg g_wr_req = 1'b0;
    reg [15:0] g_wr_addr;
    reg [7:0] g_wr_data;

    // from clk_mem
    reg doc_ack = 1'b0;
    reg [7:0] doc_q;
    reg g_rd_ack = 1'b0;
    reg [7:0] g_rd_q;
    reg g_wr_ack = 1'b0;

    assign snd_doc_q = doc_q;
    assign snd_glu_q = g_data;
    assign snd_glu_ready = g_valid && g_addr == snd_glu_addr;

    always @(posedge clk_sys) begin
        if (snd_doc_rd) begin
            doc_addr <= snd_doc_addr;
            doc_req <= ~doc_req;
        end

        if (g_rd_busy && g_rd_ack == g_rd_req) begin
            g_rd_busy <= 1'b0;
            // unless a write came meanwhile
            if (!g_stale) begin
                g_addr <= g_rd_addr;
                g_data <= g_rd_q;
                g_valid <= 1'b1;
            end
        end else if (!g_rd_busy && g_wr_req == g_wr_ack && !snd_glu_wr &&
                !(g_valid && g_addr == snd_glu_addr)) begin
            g_rd_addr <= snd_glu_addr;
            g_rd_req <= ~g_rd_req;
            g_rd_busy <= 1'b1;
            g_stale <= 1'b0;
        end

        // at most one per DOC slot (~1.1 us)
        if (snd_glu_wr) begin
            g_wr_addr <= snd_glu_addr;
            g_wr_data <= snd_glu_din;
            g_wr_req <= ~g_wr_req;
            g_addr <= snd_glu_addr;
            g_data <= snd_glu_din;
            g_valid <= 1'b1;
            g_stale <= 1'b1;
        end
    end

    ///////////////////////////////////////////////////////////////////
    // PSRAM (clk_mem)

    reg [22:0] ps_addr;
    reg [15:0] ps_din;
    reg [1:0] ps_wtbt;
    reg ps_rd = 1'b0;
    reg ps_we = 1'b0;
    reg [5:0] ps_rlen;
    wire [15:0] ps_dout;
    wire ps_ready;
    wire ps_dvalid;

    psram #(
        .MHZ(MHZ),
        .MAX_BURST(BURST))
    psram(
        .clk(clk_mem),
        .init(init),

        .PSRAM_CLK(PSRAM_CLK),
        .PSRAM_SIO(PSRAM_SIO),
        .PSRAM_CE(PSRAM_CE),

        .addr(ps_addr),
        .din(ps_din),
        .dout(ps_dout),
        .wtbt(ps_wtbt),
        .rd(ps_rd),
        .we(ps_we),
        .ready(ps_ready),
        .rlen(ps_rlen),
        .dvalid(ps_dvalid)
    );

    // prefetch request from the video side
    reg [2:0] pf_tgl_s = 3'd0;
    always @(posedge clk_mem)
        pf_tgl_s <= {pf_tgl_s[1:0], pf_tgl};
    wire pf_start = pf_tgl_s[2] ^ pf_tgl_s[1];

    // the line in each buffer, for the write snoop
    reg [8:0] buf_line [0:1];
    reg [3:0] buf_pal [0:1];
    reg [15:0] buf_scb [0:1];

    // jobs: 0 SCB, 1 palette, 2 pixels, 3-10 Apple II rows (window = job - 3)
    reg pf_pending = 1'b0;
    reg pf_active = 1'b0;
    reg pf_buf = 1'b0;
    reg [8:0] pf_line;
    reg [3:0] pf_job;
    reg [16:0] pf_src;
    reg [9:0] pf_dst;
    reg [7:0] pf_words;

    wire [7:0] pf_y = row_y(pf_line);
    // window of the job after the current one
    wire [2:0] pf_wn = pf_job[2:0] - 3'd2;

    // words in the next burst: up to BURST, not across a 1 KB PSRAM page
    wire [9:0] pf_page_words = 10'd512 - {1'b0, pf_src[9:1]};
    wire [7:0] pf_max = pf_words < BURST ? pf_words : BURST;
    wire [7:0] pf_burst = pf_page_words < {2'b0, pf_max} ? pf_page_words[7:0] : pf_max;
    // the burst being read, and whether it ends the job
    reg [7:0] pf_cur;
    reg pf_last;
    reg [15:0] pf_pix_base;

    localparam ST_IDLE = 4'd0;
    localparam ST_WAIT = 4'd1;
    localparam ST_CPU_RD = 4'd2;
    localparam ST_SNOOP = 4'd3;
    localparam ST_SCB = 4'd4;
    localparam ST_BURST = 4'd5;
    localparam ST_DOC_RD = 4'd6;
    localparam ST_GLU_RD = 4'd7;

    reg [3:0] state = ST_IDLE;
    reg [3:0] next_state;
    reg [2:0] holdoff;
    reg [7:0] burst_left;
    reg hi_byte;
    reg [7:0] hi_data;
    reg [2:0] snoop_phase;

    // where a CPU write lands in each buffer, in the SHR and the Apple II layouts
    // phase {buffer, place}: places 0-2 SHR (shr_index), 3 Apple II row
    wire snoop_b = snoop_phase[2];
    // the line values of the buffer of the next phase, a clock ahead (timing)
    wire [2:0] snoop_next = snoop_phase + 3'd1;
    wire sn_b = state == ST_SNOOP ? snoop_next[2] : 1'b0;
    reg [7:0] sn_y;
    reg [15:0] sn_pb;
    reg [3:0] sn_pal;
    reg [15:0] sn_scb;
    always @(posedge clk_mem) begin
        sn_y <= row_y(buf_line[sn_b]);
        sn_pb <= pix_base(buf_line[sn_b][7:0]);
        sn_pal <= buf_pal[sn_b];
        sn_scb <= buf_scb[sn_b];
    end
    wire [10:0] snoop_at = snoop_phase[1:0] == 2'd3 ?
        ii_index(wr_addr, sn_y) :
        shr_index(snoop_phase[1:0], wr_addr, sn_pb, sn_pal, sn_scb);

    always @(posedge clk_mem) begin
        ps_rd <= 1'b0;
        ps_we <= 1'b0;
        lb_we <= 1'b0;

        if (pf_start)
            pf_pending <= 1'b1;

        case (state)
            ST_IDLE: begin
                if (pf_pending) begin
                    // a new line restarts the fetch, unfinished or not
                    pf_pending <= 1'b0;
                    pf_active <= 1'b1;
                    pf_buf <= ~cur_buf;
                    pf_line <= pf_v;
                    pf_pix_base <= pix_base(pf_v[7:0]);
                    buf_line[~cur_buf] <= pf_v;
                    // read at the end of the line before, at $9D00 + (V + 1)[7:0]
                    buf_scb[~cur_buf] <= {8'h9d, pf_v[7:0]};
                    pf_job <= 4'd0;
                end else if (ps_ready) begin
                    // a GLU write goes before the DOC read that may want its byte
                    if (g_wr_req != g_wr_ack) begin
                        ps_addr <= {5'd0, 2'b10, g_wr_addr};
                        ps_din <= {8'd0, g_wr_data};
                        ps_wtbt <= 2'b00;
                        ps_we <= 1'b1;
                        g_wr_ack <= g_wr_req;
                        holdoff <= 3'd4;
                        state <= ST_WAIT;
                        next_state <= ST_IDLE;
                    end else if (doc_req != doc_ack) begin
                        ps_addr <= {5'd0, 2'b10, doc_addr};
                        ps_wtbt <= 2'b00;
                        ps_rd <= 1'b1;
                        holdoff <= 3'd4;
                        state <= ST_WAIT;
                        next_state <= ST_DOC_RD;
                    end else if (wr_req != wr_ack) begin
                        ps_addr <= {6'd0, wr_addr};
                        ps_din <= {8'd0, wr_data};
                        ps_wtbt <= 2'b00;
                        ps_we <= 1'b1;
                        holdoff <= 3'd4;
                        snoop_phase <= 3'd0;
                        state <= ST_WAIT;
                        next_state <= ST_SNOOP;
                    end else if (rd_req != rd_ack) begin
                        ps_addr <= {6'd0, rd_addr};
                        ps_wtbt <= 2'b00;
                        ps_rd <= 1'b1;
                        holdoff <= 3'd4;
                        state <= ST_WAIT;
                        next_state <= ST_CPU_RD;
                    end else if (g_rd_req != g_rd_ack) begin
                        ps_addr <= {5'd0, 2'b10, g_rd_addr};
                        ps_wtbt <= 2'b00;
                        ps_rd <= 1'b1;
                        holdoff <= 3'd4;
                        state <= ST_WAIT;
                        next_state <= ST_GLU_RD;
                    end else if (pf_active) begin
                        if (pf_job == 4'd0) begin
                            ps_addr <= {6'd0, 1'b1, buf_scb[pf_buf]};
                            ps_wtbt <= 2'b00;
                            ps_rd <= 1'b1;
                            holdoff <= 3'd4;
                            state <= ST_WAIT;
                            next_state <= ST_SCB;
                        end else begin
                            ps_addr <= {6'd0, pf_src};
                            ps_wtbt <= 2'b11;
                            ps_rlen <= pf_burst[5:0];
                            ps_rd <= 1'b1;
                            burst_left <= pf_burst;
                            pf_cur <= pf_burst;
                            pf_last <= pf_burst == pf_words;
                            hi_byte <= 1'b0;
                            holdoff <= 3'd4;
                            state <= ST_BURST;
                        end
                    end
                end
            end

            ST_WAIT: begin
                if (holdoff != 3'd0)
                    holdoff <= holdoff - 3'd1;
                else if (ps_ready)
                    state <= next_state;
            end

            ST_CPU_RD: begin
                rd_q <= ps_dout[7:0];
                rd_ack <= rd_req;
                state <= ST_IDLE;
            end

            ST_DOC_RD: begin
                doc_q <= ps_dout[7:0];
                doc_ack <= doc_req;
                state <= ST_IDLE;
            end

            ST_GLU_RD: begin
                g_rd_q <= ps_dout[7:0];
                g_rd_ack <= g_rd_req;
                state <= ST_IDLE;
            end

            ST_SNOOP: begin
                // every place of the byte in both buffers, one per clock
                snoop_phase <= snoop_phase + 3'd1;
                lb_wd <= wr_data;
                lb_wa <= {snoop_b, snoop_at[9:0]};
                lb_we <= snoop_at[10];
                if (snoop_phase == 3'd7) begin
                    wr_ack <= wr_req;
                    state <= ST_IDLE;
                end
            end

            ST_SCB: begin
                lb_wa <= {pf_buf, LB_SCB};
                lb_wd <= ps_dout[7:0];
                lb_we <= 1'b1;
                buf_pal[pf_buf] <= ps_dout[3:0];
                pf_job <= 4'd1;
                pf_src <= {1'b1, 16'h9e00 + {7'd0, ps_dout[3:0], 5'd0}};
                pf_dst <= LB_PAL;
                pf_words <= 8'd16;
                state <= ST_IDLE;
            end

            ST_BURST: begin
                if (holdoff != 3'd0)
                    holdoff <= holdoff - 3'd1;
                if (ps_dvalid) begin
                    lb_wa <= {pf_buf, pf_dst};
                    lb_wd <= ps_dout[7:0];
                    lb_we <= 1'b1;
                    hi_data <= ps_dout[15:8];
                    hi_byte <= 1'b1;
                    pf_dst <= pf_dst + 10'd1;
                    burst_left <= burst_left - 8'd1;
                end else if (hi_byte) begin
                    lb_wa <= {pf_buf, pf_dst};
                    lb_wd <= hi_data;
                    lb_we <= 1'b1;
                    hi_byte <= 1'b0;
                    pf_dst <= pf_dst + 10'd1;
                end else if (holdoff == 3'd0 && ps_ready && burst_left == 8'd0) begin
                    state <= ST_IDLE;
                    if (!pf_last) begin
                        pf_src <= pf_src + {8'd0, pf_cur, 1'b0};
                        pf_words <= pf_words - pf_cur;
                    end else if (pf_job == 4'd10) begin
                        pf_active <= 1'b0;
                    end else begin
                        pf_job <= pf_job + 4'd1;
                        if (pf_job == 4'd1) begin
                            pf_src <= {1'b1, pf_pix_base};
                            pf_dst <= LB_PIX;
                            pf_words <= 8'd80;
                        end else begin
                            pf_src <= ii_base(pf_wn, pf_y);
                            pf_dst <= {1'b0, pf_wn, 6'd0};
                            pf_words <= 8'd24;
                        end
                    end
                end
            end

            default: state <= ST_IDLE;
        endcase

        if (init) begin
            state <= ST_IDLE;
            pf_active <= 1'b0;
            pf_pending <= 1'b0;
        end
    end

endmodule
