// uPD7220. It draws in the video RAM at the speed of the original; video.sv shows it.

module gdc(
    input clk, // 32 MHz
    input ce, // 4.167 MHz, twice the word clock
    input reset,

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input a0,
    input [7:0] din,
    output [7:0] dout,

    output reg drq,
    input dack,
    input [7:0] dma_din,
    output [7:0] dma_dout,

    // video RAM, words
    output reg mem_rd,
    output reg mem_wr,
    output [17:0] mem_addr,
    output reg [15:0] mem_din,
    input [15:0] mem_dout,
    input mem_done,

    // for the display
    output reg [127:0] areas, // those of the frame that is being shown
    output graph_mode,
    output mixed_mode,
    output reg display,
    output reg [7:0] words,
    output reg [7:0] pitch,
    output reg [3:0] zoom_v,
    output reg [4:0] row_lines,
    output [17:0] cursor_addr,
    output cursor_on,
    output reg [4:0] cursor_top,
    output reg [4:0] cursor_bottom,
    output blink_off
);

    reg [7:0] mode;
    assign graph_mode = {mode[5], mode[1]} == 2'b01;
    wire char_mode = {mode[5], mode[1]} == 2'b10;
    assign mixed_mode = ~graph_mode & ~char_mode;

    /////////////////  FIFO  /////////////////

    reg [8:0] fifo[16];
    reg [3:0] rp;
    reg [3:0] wp;
    reg [4:0] count;
    reg to_host;
    reg push;
    reg [7:0] push_data;

    wire empty = count == 5'd0;
    wire full = count[4];
    wire [8:0] head = fifo[rp];
    wire room = count < 5'd14; // for a word

    wire hblank;
    wire vsync;
    reg drawing;

    assign dout = a0 ? (to_host & ~empty ? head[7:0] : 8'hff) :
                  {1'b0, hblank, vsync, drq, drawing, empty & ~push, full, to_host & ~empty};

    /////////////////  SYNC  /////////////////

    reg [5:0] hs_len;
    reg [6:0] hfp_len;
    reg [6:0] hbp_len;
    reg [4:0] vs_len;
    reg [5:0] vfp_len;
    reg [5:0] vbp_len;
    reg [9:0] lines;
    reg half;
    reg [1:0] hseg; // front porch, sync, back porch and display
    reg [1:0] vseg;
    reg [7:0] hcnt;
    reg [9:0] vcnt;
    reg [7:0] hlen;
    reg [9:0] vlen;

    always @(*) begin
        case (hseg)
            2'd0: hlen = {1'b0, hfp_len};
            2'd1: hlen = {2'd0, hs_len};
            2'd2: hlen = {1'b0, hbp_len};
            2'd3: hlen = words;
        endcase
        case (vseg)
            2'd0: vlen = {4'd0, vfp_len};
            2'd1: vlen = {5'd0, vs_len};
            2'd2: vlen = {4'd0, vbp_len};
            2'd3: vlen = lines;
        endcase
    end

    assign hblank = hseg != 2'd3;
    assign vsync = vseg == 2'd1;

    reg [4:0] blink_rate;
    reg blink_steady;
    reg show_cursor;
    reg [5:0] blink_cnt;
    reg [1:0] blink;

    assign cursor_on = show_cursor & (blink_steady | ~blink[0]);
    assign blink_off = &blink; // a quarter of the time

    always @(posedge clk) begin
        if (ce) begin
            half <= ~half;
            if (half) begin
                hcnt <= hcnt + 8'd1;
                if (hcnt + 8'd1 >= hlen) begin
                    hcnt <= 8'd0;
                    hseg <= hseg + 2'd1;
                    if (hseg == 2'd3) begin
                        vcnt <= vcnt + 10'd1;
                        if (vcnt + 10'd1 == vlen | vlen == 10'd1) begin
                            vcnt <= 10'd0;
                            vseg <= vseg + 2'd1;
                            if (vseg == 2'd3) begin
                                blink_cnt <= blink_cnt + 6'd1;
                                if (blink_cnt + 6'd1 >= {blink_rate, 1'b0}) begin
                                    blink_cnt <= 6'd0;
                                    blink <= blink + 2'd1;
                                end
                            end
                        end
                    end
                end
            end
        end
        if (reset)
            {half, hseg, vseg, hcnt, vcnt, blink, blink_cnt} <= 31'd0;
    end

    /////////////////  COMMANDS  /////////////////

    reg [7:0] cmd;
    reg [3:0] n; // parameters received
    reg [7:0] p1;
    reg [7:0] p2;
    reg [7:0] pram[16];
    reg [3:0] zoom_draw;

    reg [17:0] ead;
    reg [15:0] mask;
    reg [2:0] dir;
    reg [4:0] figure;
    reg [13:0] dc;
    reg gd;
    reg [13:0] d;
    reg [13:0] d2;
    reg [13:0] d1;
    reg [13:0] dm;
    reg [15:0] pattern;

    assign cursor_addr = ead;

    wire [127:0] all_areas;

    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : flat
            assign all_areas[g * 8 +: 8] = pram[g];
        end
    endgenerate

    // the programs change them in the vertical retrace
    reg old_active;

    always @(posedge clk) begin
        old_active <= vseg == 2'd3;
        if (reset | (vseg == 2'd3 & ~old_active))
            areas <= all_areas;
    end

    /////////////////  DRAWING  /////////////////

    localparam DOT = 4'd0;
    localparam LINE = 4'd1;
    localparam ARC = 4'd2;
    localparam RECT = 4'd3;
    localparam CHAR = 4'd4;
    localparam WDAT = 4'd5;
    localparam RDAT = 4'd6;
    localparam DMAW = 4'd7;
    localparam DMAR = 4'd8;
    localparam CURD = 4'd9;

    localparam IDLE = 3'd0;
    localparam SLOT = 3'd1;
    localparam READ = 3'd2;
    localparam WRITE = 3'd3;
    localparam STEP = 3'd4;
    localparam DATA = 3'd5;

    reg [2:0] state;
    reg [3:0] op;
    reg [2:0] slot; // a cycle takes 4 clocks of ce
    reg [13:0] i;
    reg [13:0] j;
    reg [3:0] zi;
    reg [3:0] zj;
    reg odd; // line of a character, that goes back
    reg signed [15:0] err;
    reg [13:0] radius;
    reg [2:0] move;
    reg [13:0] row;
    reg low; // half of a word in the DMA
    reg [15:0] data;

    wire bits = graph_mode | (mixed_mode & gd);
    wire [1:0] half_sel = cmd[4:3];
    reg [1:0] logic_op; // of the last write, the figures use it too
    wire transfer = op >= WDAT;
    wire allowed = ~mode[4] | ~display | vseg != 2'd3 | hseg == 2'd0 | hseg == 2'd2;

    assign mem_addr = ead;

    reg [3:0] bit_index;
    reg [15:0] source;
    reg [15:0] enable;

    always @(*) begin
        case (op)
            CHAR: bit_index = {1'b0, odd ? ~j[2:0] : j[2:0]};
            RECT: bit_index = j[3:0];
            default: bit_index = i[3:0];
        endcase
        if (op == WDAT)
            source = bits ? {16{pattern[0]}} : pattern;
        else if (op == DMAW)
            source = data;
        else
            source = bits ? {16{pattern[bit_index]}} : pattern;
        enable = mask;
        if (transfer & half_sel == 2'b10)
            enable[15:8] = 8'd0;
        if (transfer & half_sel == 2'b11)
            enable[7:0] = 8'd0;
        case (logic_op)
            2'd0: mem_din = (mem_dout & ~enable) | (source & enable);
            2'd1: mem_din = mem_dout ^ (source & enable);
            2'd2: mem_din = mem_dout & ~(source & enable);
            2'd3: mem_din = mem_dout | (source & enable);
        endcase
    end

    // the next pixel, or word
    wire down = move == 3'd7 | move == 3'd0 | move == 3'd1;
    wire up = move == 3'd3 | move == 3'd4 | move == 3'd5;
    wire right = move == 3'd1 | move == 3'd2 | move == 3'd3;
    wire left = move == 3'd5 | move == 3'd6 | move == 3'd7;
    wire [7:0] rows = mixed_mode & gd ? {1'b0, pitch[7:1]} : pitch;
    wire next_right = right & (transfer | mask[15]);
    wire next_left = left & (transfer | mask[0]);
    wire [17:0] next_ead = ead + (down ? {10'd0, rows} : 18'd0) - (up ? {10'd0, rows} : 18'd0) +
                           {17'd0, next_right} - {17'd0, next_left};
    wire [15:0] next_mask = transfer ? mask : right ? {mask[14:0], mask[15]} : left ? {mask[0], mask[15:1]} : mask;

    wire signed [15:0] err_line = err + {{2{err[15] ? d1[13] : d2[13]}}, err[15] ? d1 : d2};
    wire along = err[15]; // in the axis, or in the diagonal
    wire [13:0] side = i[0] ? d2 : d;
    wire row_end = j == d - 14'd1 & zj == zoom_draw;
    wire dots_end = op == CHAR ? row_end & zi == zoom_draw & i == dc :
                    op == RECT ? (j + 14'd1 >= side) & i == dc : i == dc;
    wire draw = op != ARC | i >= dm;

    reg turn; // second step at the end of the line of a character

    always @(*) begin
        move = dir;
        case (op)
            LINE, ARC: move = along ^ dir[0] ? dir : dir + 3'd1;
            RECT: if (i != 14'd0 & j == 14'd0) move = dir + 3'd2;
            // to the next line of the character: straight, or slanted
            CHAR: if (row_end) move = ~figure[4] ? (odd ? dir - 3'd2 : dir + 3'd2) : (odd ? dir - 3'd3 : dir + 3'd1);
            default: ;
        endcase
    end

    reg [7:0] dma_low;
    assign dma_dout = half_sel == 2'b11 | low ? data[15:8] : data[7:0];

    wire pop = ~to_host & ~empty & state == IDLE & ~push;
    wire [3:0] count_n = n + 4'd1;
    integer k;

    always @(posedge clk) begin
        mem_rd <= 1'b0;
        mem_wr <= 1'b0;
        push <= 1'b0;
        if (ce & slot != 3'd0)
            slot <= slot - 3'd1;

        /////////////////  PROCESSOR  /////////////////

        case (state)
            SLOT:
                if (slot == 3'd0 & allowed) begin
                    slot <= 3'd4;
                    mem_rd <= 1'b1;
                    state <= READ;
                end
            READ:
                if (mem_done) begin
                    if (op == RDAT | op == DMAR) begin
                        data <= mem_dout;
                        state <= DATA;
                        low <= 1'b0;
                        drq <= op == DMAR;
                    end else begin
                        mem_wr <= draw;
                        state <= draw ? WRITE : STEP;
                    end
                end
            WRITE:
                if (mem_done)
                    state <= STEP;
            STEP: begin
                ead <= next_ead;
                mask <= next_mask;
                state <= SLOT;
                i <= i + 14'd1;
                case (op)
                    LINE: err <= err_line;
                    ARC: begin
                        if (along) begin
                            err <= err + {1'b0, i + 14'd1, 1'b0};
                        end else begin
                            err <= err + {1'b0, i + 14'd1, 1'b0} - {1'b0, radius, 1'b0};
                            radius <= radius - 14'd1;
                        end
                    end
                    RECT: begin
                        dir <= move;
                        i <= i;
                        j <= j + 14'd1;
                        if (j + 14'd1 >= side) begin
                            j <= 14'd0;
                            i <= i + 14'd1;
                        end
                    end
                    CHAR: begin
                        i <= i;
                        zj <= zj + 4'd1;
                        if (zj == zoom_draw) begin
                            zj <= 4'd0;
                            j <= j + 14'd1;
                        end
                        if (row_end) begin
                            j <= 14'd0;
                            odd <= ~odd;
                            dir <= dir + 3'd4;
                            zi <= zi + 4'd1;
                            if (zi == zoom_draw) begin
                                zi <= 4'd0;
                                i <= i + 14'd1;
                                pattern <= {2{pram[4'd15 - {1'b0, i[2:0] + 3'd1}]}};
                            end
                        end
                    end
                    DMAW, DMAR: begin
                        i <= i;
                    end
                    default: ;
                endcase
                if (op == DMAW) begin
                    state <= row == 14'h3fff ? IDLE : DATA;
                    drq <= row != 14'h3fff;
                end else if (op == DMAR) begin
                    state <= row == 14'h3fff ? IDLE : SLOT;
                end else if (dots_end) begin
                    state <= IDLE;
                end
                if (op == WDAT ? i == dc : op == DMAW | op == DMAR ? row == 14'h3fff : dots_end) begin
                    dc <= 14'd0;
                    d <= 14'd8;
                    d2 <= 14'd8;
                    d1 <= 14'h3fff;
                    dm <= 14'h3fff;
                    gd <= op == WDAT & gd;
                    drawing <= 1'b0;
                end
            end
            DATA:
                if (op == CURD) begin
                    if (~push) begin
                        push <= 1'b1;
                        i <= i + 14'd1;
                        case (i[2:0])
                            3'd0: push_data <= ead[7:0];
                            3'd1: push_data <= ead[15:8];
                            3'd2: push_data <= {6'd0, ead[17:16]};
                            3'd3: push_data <= mask[7:0];
                            default: push_data <= mask[15:8];
                        endcase
                        if (i[2:0] == 3'd4)
                            state <= IDLE;
                    end
                end else if (op == RDAT) begin
                    if (room & ~push) begin
                        push <= 1'b1;
                        low <= 1'b1;
                        push_data <= half_sel == 2'b11 | low ? data[15:8] : data[7:0];
                        if (low | half_sel != 2'b00) begin
                            // dc is the number of words
                            state <= STEP;
                        end
                    end
                end else if (dack) begin
                    // a rectangle of dc + 1 lines of d + 1 bytes, or d + 2
                    j <= j + 14'd1;
                    if (j == (op == DMAR ? d + 14'd1 : d)) begin
                        j <= 14'd0;
                        row <= row - 14'd1;
                    end
                    low <= ~low;
                    if (op == DMAW)
                        data <= half_sel == 2'b00 & low ? {dma_din, data[7:0]} : half_sel == 2'b11 ? {dma_din, 8'd0} : {8'd0, dma_din};
                    if (low | half_sel != 2'b00) begin
                        drq <= 1'b0;
                        low <= 1'b0;
                        state <= op == DMAR ? STEP : SLOT;
                    end
                end
            default: ;
        endcase

        /////////////////  INTERPRETER  /////////////////

        if (pop) begin
            rp <= rp + 4'd1;
            if (head[8]) begin
                cmd <= head[7:0];
                n <= 4'd0;
                casez (head[7:0])
                    8'h00: begin
                        display <= 1'b0;
                        drawing <= 1'b0;
                    end
                    8'h6b: display <= 1'b1;
                    8'b0000110?, 8'b0000111?: display <= head[0];
                    8'h4c: begin
                        dc <= 14'd0;
                        d <= 14'd8;
                        d2 <= 14'd8;
                        d1 <= 14'h3fff;
                        dm <= 14'h3fff;
                        gd <= 1'b0;
                    end
                    8'b0111????: n <= head[3:0];
                    8'h6c: begin // FIGD
                        state <= SLOT;
                        op <= figure[3] ? RECT : figure[2] ? ARC : figure[0] ? LINE : DOT;
                        pattern <= {pram[9], pram[8]};
                        drawing <= 1'b1;
                        err <= figure[2] ? -{2'd0, d} : {{2{d[13]}}, d};
                        radius <= d;
                    end
                    8'h68: begin // GCHRD
                        state <= SLOT;
                        op <= CHAR;
                        pattern <= {2{pram[15]}};
                        drawing <= 1'b1;
                    end
                    8'b101??0??: begin
                        state <= SLOT;
                        op <= RDAT;
                        to_host <= 1'b1;
                        if (dc != 14'd0)
                            dc <= dc - 14'd1;
                    end
                    8'he0: begin
                        state <= DATA;
                        op <= CURD;
                        to_host <= 1'b1;
                    end
                    8'b001??0??: logic_op <= head[1:0];
                    8'b001??1??: begin
                        logic_op <= head[1:0];
                        state <= DATA;
                        op <= DMAW;
                        drq <= 1'b1;
                    end
                    8'b101??1??: begin
                        state <= SLOT;
                        op <= DMAR;
                    end
                    default: ;
                endcase
                {i, j, zi, zj, odd, low} <= 38'd0;
                row <= dc;
            end else begin
                if (~&n)
                    n <= n + 4'd1;
                if (n == 4'd0)
                    p1 <= head[7:0];
                casez (cmd)
                    8'h00, 8'b0000111?:
                        case (n)
                            4'd0: mode <= head[7:0];
                            4'd1: begin
                                words <= head[7:0] + 8'd2;
                                pitch <= head[7:0] + 8'd2;
                            end
                            4'd2: begin
                                hs_len <= {1'b0, head[4:0]} + 6'd1;
                                vs_len[2:0] <= head[7:5];
                            end
                            4'd3: begin
                                vs_len[4:3] <= head[1:0];
                                hfp_len <= {1'b0, head[7:2]} + 7'd1;
                            end
                            4'd4: hbp_len <= {1'b0, head[5:0]} + 7'd1;
                            4'd5: vfp_len <= head[5:0];
                            4'd6: lines[7:0] <= head[7:0];
                            4'd7: begin
                                lines[9:8] <= head[1:0];
                                vbp_len <= head[7:2];
                            end
                            default: ;
                        endcase
                    8'h4b:
                        case (n)
                            4'd0: {show_cursor, row_lines} <= {head[7], head[4:0]};
                            4'd1: {blink_rate[1:0], blink_steady, cursor_top} <= head[7:0];
                            4'd2: {cursor_bottom, blink_rate[4:2]} <= head[7:0];
                            default: ;
                        endcase
                    8'h46: if (n == 4'd0) {zoom_v, zoom_draw} <= head[7:0];
                    8'h47: if (n == 4'd0) pitch <= head[7:0];
                    8'h49:
                        case (n)
                            4'd0: ead[7:0] <= head[7:0];
                            4'd1: {ead[17:16], ead[15:8]} <= {2'd0, head[7:0]};
                            4'd2: begin
                                ead[17:16] <= head[1:0];
                                mask <= 16'd1 << head[7:4];
                            end
                            default: ;
                        endcase
                    8'h4a:
                        case (n)
                            4'd0: mask[7:0] <= head[7:0];
                            4'd1: mask[15:8] <= head[7:0];
                            default: ;
                        endcase
                    8'b0111????: pram[n] <= head[7:0];
                    8'h4c:
                        case (n)
                            4'd0: {figure, dir} <= head[7:0];
                            4'd1: dc[7:0] <= head[7:0];
                            4'd2: {gd, dc[13:8]} <= head[6:0];
                            4'd3: d[7:0] <= head[7:0];
                            4'd4: d[13:8] <= head[5:0];
                            4'd5: d2[7:0] <= head[7:0];
                            4'd6: d2[13:8] <= head[5:0];
                            4'd7: d1[7:0] <= head[7:0];
                            4'd8: d1[13:8] <= head[5:0];
                            4'd9: dm[7:0] <= head[7:0];
                            4'd10: dm[13:8] <= head[5:0];
                            default: ;
                        endcase
                    8'b001??0??:
                        // a byte, or the second of a word
                        if (n == 4'd1 | half_sel != 2'b00) begin
                            n <= 4'd0;
                            pattern <= half_sel == 2'b00 ? {head[7:0], p1} : {2{head[7:0]}};
                            op <= WDAT;
                            state <= SLOT;
                            i <= 14'd0;
                        end
                    default: ;
                endcase
            end
        end

        /////////////////  HOST  /////////////////

        if (push) begin
            fifo[wp] <= {1'b0, push_data};
            wp <= wp + 4'd1;
        end
        if (cs & wr & ~full) begin
            fifo[wp] <= {a0, din};
            wp <= wp + 4'd1;
        end
        if (to_host & cs & rd & a0 & ~empty)
            rp <= rp + 4'd1;
        count <= count + {4'd0, push | (cs & wr & ~full)} - {4'd0, pop | (to_host & cs & rd & a0 & ~empty)};

        // a transfer to the host discards what was waiting, and a command ends it
        if (pop & head[8] & (head[7:5] == 3'b101 & ~head[2] | head[7:0] == 8'he0)) begin
            rp <= 4'd0;
            wp <= 4'd0;
            count <= 5'd0;
        end
        if (cs & wr & to_host) begin
            to_host <= 1'b0;
            push <= 1'b0;
            fifo[0] <= {a0, din};
            rp <= 4'd0;
            wp <= 4'd1;
            count <= 5'd1;
            if (op == RDAT | op == CURD)
                state <= IDLE;
        end
        // a reset is executed at once
        if (cs & wr & a0 & din == 8'h00) begin
            state <= IDLE;
            drq <= 1'b0;
            to_host <= 1'b0;
            fifo[0] <= 9'h100;
            rp <= 4'd0;
            wp <= 4'd1;
            count <= 5'd1;
        end

        if (reset) begin
            {state, op, slot, drq, drawing, display, to_host, count, rp, wp, push} <= 28'd0;
            {cmd, n, mode, zoom_v, zoom_draw, show_cursor, blink_steady, blink_rate} <= 35'd0;
            {ead, mask, dir, figure, dc, gd, logic_op} <= 59'd0;
            {d, d2, d1, dm} <= {14'd8, 14'd8, 14'h3fff, 14'h3fff};
            {words, pitch} <= {8'd80, 8'd80};
            {row_lines, cursor_top, cursor_bottom} <= {5'd15, 10'd0};
            {hs_len, hfp_len, hbp_len} <= {6'd3, 7'd7, 7'd19};
            {vs_len, vfp_len, vbp_len, lines} <= {5'd16, 6'd1, 6'd4, 10'd400};
            for (k = 0; k < 16; k = k + 1)
                pram[k] <= 8'd0;
        end
    end

endmodule
