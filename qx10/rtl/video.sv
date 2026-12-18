// The picture, at 640x400 and 70 Hz: the 19.3 kHz and 46 Hz of the original are out of the range
// of a VGA monitor. It takes from the GDC what to show, not its timing. The glow that the dots
// leave in the phosphor is in the SDRAM, with 4 bits for each one: the step of the curve.

module video(
    input clk, // 32 MHz
    input clk_vid, // 25.26 MHz
    input reset,

    // from the GDC, quasi-static
    input [127:0] areas,
    input graph_mode,
    input mixed_mode,
    input display,
    input [7:0] words,
    input [7:0] pitch,
    input [3:0] zoom_v,
    input [3:0] zoom_h,
    input [4:0] row_lines,
    input [17:0] cursor_addr,
    input cursor_on,
    input [4:0] cursor_top,
    input [4:0] cursor_bottom,
    input blink_off,

    // another character generator
    input font_wr,
    input [11:0] font_addr,
    input [7:0] font_din,

    // groups of 8 words
    output reg mem_rd,
    output reg [15:3] mem_addr,
    input [127:0] mem_dout,
    input mem_valid,

    input persistence,
    output reg glow_rd,
    output [12:0] glow_raddr, // groups of 8 words
    input glow_valid,
    output reg glow_wr,
    output [13:0] glow_waddr, // groups of 4 words
    output reg [63:0] glow_dout,
    input glow_done,

    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb,
    output reg [3:0] level
);

    /////////////////  RASTER  /////////////////

    reg [9:0] h;
    reg [8:0] v;
    reg line_t; // read the line that follows
    reg first;
    reg bank; // of the line being read
    reg ahead; // it will be shown
    reg behind; // the line before this one was shown

    initial {h, v, line_t, first, bank} = 22'd0;

    always @(posedge clk_vid) begin
        h <= h + 10'd1;
        if (h == 10'd799) begin
            h <= 10'd0;
            v <= v == 9'd448 ? 9'd0 : v + 9'd1;
        end
        if (h == 10'd799) begin
            // each line reads the next one, and the line 448 the first: now v ends, and in v + 1 it
            // will read v + 2
            first <= v == 9'd447;
            bank <= v == 9'd448 | (v != 9'd447 & v[0]);
            ahead <= v >= 9'd447 | v < 9'd398;
            behind <= v < 9'd400;
        end
        if (h == 10'd4)
            line_t <= ~line_t;
    end

    /////////////////  FETCH  /////////////////

    reg [2:0] line_s;
    wire start = line_s[2] ^ line_s[1];

    always @(posedge clk)
        line_s <= {line_s[1:0], line_t};

    reg [15:0] buffer[256];
    reg we;
    reg [7:0] waddr;
    reg [15:0] wdata;

    always @(posedge clk)
        if (we)
            buffer[waddr] <= wdata;

    reg [1:0] area;
    reg [15:0] line_addr;
    reg [9:0] left; // lines of the area
    reg [4:0] row;
    reg [3:0] zv;
    reg image;

    // of each bank, for the display
    reg [1:0] m_image;
    reg [1:0] m_show;
    reg [4:0] m_row[2];
    reg [1:0] m_cursor;
    reg [6:0] m_col[2];

    reg [127:0] frame_areas; // they do not change while the picture is drawn
    wire [31:0] descriptor = frame_areas[area * 32 +: 32];
    wire d_image = graph_mode | (mixed_mode & descriptor[30]);
    wire [6:0] wanted = image & mixed_mode ? words[7:1] : words > 8'd80 ? 7'd80 : words[6:0];
    wire [7:0] step = image & mixed_mode ? {1'b0, pitch[7:1]} : pitch;
    wire [15:0] cursor_col = cursor_addr[15:0] - line_addr;

    reg [2:0] state;
    reg [7:0] offset; // of the word in the line, can be below 0 at the start
    reg [2:0] word;
    reg [127:0] group;

    localparam IDLE = 3'd0;
    localparam AREA = 3'd1;
    localparam LINE = 3'd2;
    localparam ASK = 3'd3;
    localparam GET = 3'd4;
    localparam PUT = 3'd5;
    localparam NEXT = 3'd6;
    localparam AREA_NEXT = 3'd7;

    wire [7:0] next_offset = offset + 8'd1;

    always @(posedge clk) begin
        mem_rd <= 1'b0;
        we <= 1'b0;
        case (state)
            IDLE:
                if (start) begin
                    state <= LINE;
                    if (first) begin
                        area <= 2'd0;
                        frame_areas <= areas;
                        state <= AREA;
                    end
                end
            AREA: begin
                line_addr <= descriptor[15:0];
                left <= descriptor[29:20];
                image <= d_image;
                row <= 5'd0;
                zv <= 4'd0;
                state <= LINE;
            end
            LINE: begin
                m_image[bank] <= image;
                m_show[bank] <= display;
                m_row[bank] <= row;
                m_col[bank] <= cursor_col[6:0];
                m_cursor[bank] <= ~image & cursor_on & cursor_col < 16'd80 & row >= cursor_top & row <= cursor_bottom;
                mem_addr <= line_addr[15:3];
                offset <= 8'd0 - {5'd0, line_addr[2:0]};
                state <= ASK;
            end
            ASK: begin
                mem_rd <= 1'b1;
                state <= GET;
                word <= 3'd0;
            end
            GET:
                if (mem_valid) begin
                    group <= mem_dout;
                    mem_addr <= mem_addr + 13'd1;
                    state <= PUT;
                end
            PUT: begin
                we <= offset < {1'b0, wanted};
                waddr <= {bank, offset[6:0]};
                wdata <= group[15:0];
                group <= {16'd0, group[127:16]};
                offset <= next_offset;
                word <= word + 3'd1;
                if (&word)
                    state <= ~next_offset[7] & next_offset[6:0] >= wanted ? NEXT : ASK;
            end
            NEXT: begin
                state <= IDLE;
                zv <= zv + 4'd1;
                if (zv == zoom_v) begin
                    zv <= 4'd0;
                    left <= left - 10'd1;
                    row <= row + 5'd1;
                    if (image | row == row_lines) begin
                        row <= 5'd0;
                        line_addr <= line_addr + {8'd0, step};
                    end
                    if (left == 10'd1) begin
                        // the data sheet gives two areas to the mixed mode, but CP/M has its status line
                        // in the third. A length of 0 is 1024.
                        area <= area + 2'd1;
                        state <= AREA_NEXT;
                    end
                end
            end
            AREA_NEXT: begin
                line_addr <= descriptor[15:0];
                left <= descriptor[29:20];
                image <= d_image;
                row <= 5'd0;
                state <= IDLE;
            end
            default: state <= IDLE;
        endcase
        if (reset) begin
            state <= IDLE;
            m_show <= 2'd0; // or the last lines fill the screen
        end
    end

    /////////////////  PIXELS  /////////////////

    reg [7:0] font[4096];
    initial $readmemh("rom/font.hex", font);

    always @(posedge clk)
        if (font_wr)
            font[font_addr] <= font_din;

    // 1: source pixel. 2: word. 3: dots of the character. 4: output
    reg [9:0] sx;
    reg [3:0] zx;
    reg show_bank;
    reg image_1;
    reg show_1;
    reg [4:0] row_1;
    reg cursor_1;
    reg [6:0] col_1;
    reg [1:0] cursor_s;
    reg [1:0] blink_s;
    wire active = h < 10'd640 & v < 9'd400;

    always @(posedge clk_vid) begin
        blink_s <= {blink_s[0], blink_off};
        if (h == 10'd799) begin
            sx <= 10'd0;
            zx <= 4'd0;
        end else if (zx == zoom_h) begin
            zx <= 4'd0;
            sx <= sx + 10'd1;
        end else begin
            zx <= zx + 4'd1;
        end
        // the fetch changes the other bank
        if (h == 10'd798) begin
            show_bank <= v == 9'd448 ? 1'b0 : ~v[0];
        end
        if (h == 10'd799) begin
            image_1 <= m_image[show_bank];
            show_1 <= m_show[show_bank];
            row_1 <= m_row[show_bank];
            cursor_1 <= m_cursor[show_bank];
            col_1 <= m_col[show_bank];
        end
    end

    reg [15:0] word_2;
    reg [3:0] x_2;
    reg cur_2;
    reg act_2;
    reg hs_2;
    reg vs_2;
    reg hb_2;
    reg vb_2;

    always @(posedge clk_vid) begin
        word_2 <= buffer[{show_bank, image_1 ? {1'b0, sx[9:4]} : sx[9:3]}];
        x_2 <= sx[3:0];
        cur_2 <= cursor_1 & sx[9:3] == col_1;
        act_2 <= active & show_1;
        hs_2 <= ~(h >= 10'd656 & h < 10'd752);
        vs_2 <= v >= 9'd412 & v < 9'd414;
        hb_2 <= h >= 10'd640;
        vb_2 <= v >= 9'd400;
    end

    reg [7:0] dots_3;
    reg [15:0] word_3;
    reg [3:0] x_3;
    reg cur_3;
    reg act_3;
    reg hs_3;
    reg vs_3;
    reg hb_3;
    reg vb_3;

    // the lowest bit is at the left, in the font and in the graphics
    wire [7:0] attr = word_3[15:8];
    wire dot = ((dots_3[x_3[2:0]] & ~row_1[4] & ~attr[6] | cur_3) ^ attr[3]) & ~(attr[7] & blink_s[1]);
    wire pixel = act_3 & (image_1 ? word_3[x_3] : dot);

    always @(posedge clk_vid) begin
        dots_3 <= font[{word_2[7:0], row_1[3:0]}];
        word_3 <= word_2;
        x_3 <= x_2;
        cur_3 <= cur_2;
        act_3 <= act_2;
        {hs_3, vs_3, hb_3, vb_3} <= {hs_2, vs_2, hb_2, vb_2};

        glow <= next_glow;
        level <= shown;
        {hs, vs, hb, vb} <= {hs_3, vs_3, hb_3, vb_3};
    end

    /////////////////  PHOSPHOR  /////////////////

    reg [15:0] old_glow[512]; // two lines, of 160 words
    reg [15:0] new_glow[512];
    reg [15:0] old_word;
    reg [3:0] old_dot;
    reg [9:0] h_2;
    reg [9:0] h_3;
    reg [9:0] h_4;
    reg [11:0] dots;
    reg glow_s;
    reg glow_on;
    reg [1:0] start_up; // 3: waits for the memory. 2, 1: clears the glow
    wire clearing = start_up != 2'd0;
    reg [3:0] frame;
    reg [2:0] shake; // for the levels between two of the output
    reg [3:0] glow;

    // As in the monitor, what has been lit for a while leaves more glow than what was lit for an
    // instant, as when the text scrolls. But it all fades in less than a second, and the monitor takes
    // several: with the few levels of the output that is annoying. The states are:
    // 15: lit, with the full charge. 14: lit for three frames
    // 13 to 11: fades after an instant, and then goes to 4
    // 10 to 5: fades after the full charge. Or charges, if it is lit
    // 4 to 1: the end of both
    // Each step takes the frames of its period, or less if it starts late.
    reg [3:0] periods[14]; // less 1
    reg [13:0] go;
    reg [3:0] faded;
    reg [3:0] charged;
    wire [3:0] next_glow = pixel ? charged : faded;

    always @(*) begin
        case (old_dot)
            4'd15: faded = 4'd10;
            4'd14: faded = 4'd13;
            4'd11: faded = go[11] ? 4'd4 : 4'd11;
            4'd0: faded = 4'd0;
            default: faded = old_dot - {3'd0, go[old_dot]};
        endcase
        if (~glow_on | clearing)
            faded = 4'd0;
        case (old_dot)
            4'd15, 4'd10: charged = 4'd15;
            4'd14: charged = 4'd6;
            4'd4, 4'd3, 4'd2, 4'd1, 4'd0: charged = 4'd12;
            default: charged = old_dot + 4'd1;
        endcase
    end

    // what it shows, in eighths of a level of the output. Most of the light goes at once, more than in
    // the monitor, and the levels are whole or halves, that do not flicker, until the last ones.
    reg [6:0] light;

    always @(*) begin
        case (faded)
            4'd13: light = 7'd16;
            4'd12: light = 7'd12;
            4'd11: light = 7'd8;
            4'd10: light = 7'd24;
            4'd9: light = 7'd20;
            4'd8: light = 7'd16;
            4'd7: light = 7'd12;
            4'd6: light = 7'd12;
            4'd5: light = 7'd8;
            4'd4: light = 7'd8;
            4'd3: light = 7'd6;
            4'd2: light = 7'd4;
            4'd1: light = 7'd2;
            default: light = 7'd0;
        endcase
        if (pixel)
            light = ~image_1 & attr[2] ? 7'd120 : 7'd80;
    end

    // each dot goes through the 8 thresholds in 8 frames, and its neighbours have others
    wire [2:0] phase = shake + {h_3[0], h_3[1], 1'b0} + h_3[2:0] + {v[0], v[1], 1'b0} + {v[1:0], 1'b0};
    wire [2:0] threshold = {phase[0], phase[1], phase[2]};
    wire [3:0] shown = light[6:3] + {3'd0, light[2:0] > threshold};

    integer i;

    initial begin
        {frame, shake} = 7'd0;
        start_up = 2'd3;
        periods[0] = 4'd0;
        periods[1] = 4'd15;
        periods[2] = 4'd15;
        periods[3] = 4'd7;
        periods[4] = 4'd7;
        periods[5] = 4'd3;
        periods[6] = 4'd7;
        periods[7] = 4'd3;
        periods[8] = 4'd3;
        periods[9] = 4'd0;
        periods[10] = 4'd0;
        periods[11] = 4'd1;
        periods[12] = 4'd0;
        periods[13] = 4'd0;
    end

    always @(posedge clk_vid) begin
        glow_s <= persistence;
        glow_on <= glow_s;

        if (h == 10'd799 & v == 9'd420) begin
            shake <= shake + 3'd1;
            frame <= frame + 4'd1;
            for (i = 0; i < 14; i = i + 1)
                go[i] <= (frame & periods[i]) == 4'd0;
            if (clearing & ~(&start_up & reset))
                start_up <= start_up - 2'd1;
        end

        old_word <= old_glow[{show_bank, h[9:2]}];
        h_2 <= h;
        old_dot <= old_word[{h_2[1:0], 2'd0} +: 4];
        h_3 <= h_2;
        h_4 <= h_3;
        dots <= {glow, dots[11:4]};
        if (h_4 < 10'd640 & h_4[1:0] == 2'd3 & v < 9'd400)
            new_glow[{show_bank, h_4[9:2]}] <= {glow, dots};
    end

    // reads the line that follows
    reg [12:0] r_group;
    reg [4:0] r_cnt;
    reg [2:0] r_word;
    reg r_wait;
    reg r_put;
    reg [127:0] r_data;
    reg [7:0] r_index;
    reg r_bank;

    // a reset of the computer does not stop the glow
    reg [1:0] hold_s;
    wire hold = hold_s[1];

    always @(posedge clk)
        hold_s <= {hold_s[0], &start_up};

    assign glow_raddr = r_group;

    always @(posedge clk) begin
        glow_rd <= 1'b0;
        if (r_put) begin
            old_glow[{r_bank, r_index}] <= r_data[15:0];
            r_data <= {16'd0, r_data[127:16]};
            r_index <= r_index + 8'd1;
            r_word <= r_word + 3'd1;
            if (&r_word)
                r_put <= 1'b0;
        end
        if (r_wait & glow_valid) begin
            r_wait <= 1'b0;
            r_put <= 1'b1;
            r_word <= 3'd0;
            r_data <= mem_dout;
            r_group <= r_group + 13'd1;
            r_cnt <= r_cnt - 5'd1;
        end else if (~r_wait & ~r_put & r_cnt != 5'd0) begin
            glow_rd <= 1'b1;
            r_wait <= 1'b1;
        end
        if (start & ahead) begin
            r_cnt <= 5'd20;
            r_index <= 8'd0;
            r_bank <= bank;
            if (first)
                r_group <= 13'd0;
        end
        if (hold)
            {r_cnt, r_wait, r_put} <= 7'd0;
    end

    // writes the line before
    reg [13:0] w_group;
    reg [5:0] w_cnt;
    reg [2:0] w_step;
    reg [15:0] w_q;
    reg [7:0] w_index;
    reg w_bank;

    assign glow_waddr = w_group;

    always @(posedge clk)
        w_q <= new_glow[{w_bank, w_index}];

    always @(posedge clk) begin
        glow_wr <= 1'b0;
        if (w_cnt != 6'd0) begin
            if (w_step < 3'd6)
                w_step <= w_step + 3'd1;
            if (w_step < 3'd4)
                w_index <= w_index + 8'd1;
            // the word comes two clocks after its address
            if (w_step >= 3'd1 & w_step <= 3'd4)
                glow_dout <= {w_q, glow_dout[63:16]};
            if (w_step == 3'd5)
                glow_wr <= 1'b1;
            if (w_step == 3'd6 & glow_done) begin
                w_step <= 3'd0;
                w_cnt <= w_cnt - 6'd1;
                w_group <= w_group + 14'd1;
            end
        end
        if (start & first)
            w_group <= 14'd0;
        if (start & behind & ~first) begin
            w_cnt <= 6'd40;
            w_step <= 3'd0;
            w_index <= 8'd0;
            w_bank <= bank;
        end
        if (hold)
            w_cnt <= 6'd0;
    end

endmodule
