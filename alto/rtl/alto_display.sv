// Alto display controller (section 4 of the Hardware Manual): wakes the
// display, cursor and memory refresh tasks and gives the picture as words
// of 16 pixels for a frame buffer.
//
// 875 lines interlaced at 30 Hz. A line is 224 microcycles, or 48 words of
// 16 dots at 20.16 MHz: 39 with the beam on (the first one is not used) and
// 9 of horizontal blanking.

module alto_display(
    input clk,
    input reset,
    input [2:0] ph,

    input exec,
    input [3:0] task_cur,
    input [3:0] task_next,
    input task_change,
    input [3:0] f1,
    input [3:0] f2,
    input [15:0] bus,
    output reg [9:0] next_mod,
    output [15:0] wakeup,
    output line_tick,

    // Frame buffer, 1 = white
    output reg fb_we,
    output reg [9:0] fb_line,
    output reg [5:0] fb_col,
    output reg [15:0] fb_data
);

    localparam [3:0] MRT = 4'd8;
    localparam [3:0] DWT = 4'd9;
    localparam [3:0] CURT = 4'd10;
    localparam [3:0] DHT = 4'd11;
    localparam [3:0] DVT = 4'd12;

    localparam [3:0] F1_BLOCK = 4'd3;

    localparam [5:0] WORDS_VISIBLE = 6'd39;
    localparam [5:0] WORDS_LINE = 6'd48;
    localparam [8:0] LINES_FIELD = 9'd404;

    reg mrt_wake;
    reg dwt_wake;
    reg curt_wake;
    reg dht_wake;
    reg dvt_wake;
    assign wakeup = {3'd0, dvt_wake, dht_wake, curt_wake, dwt_wake, mrt_wake, 8'd0};

    reg even_field;
    reg [8:0] scanline;
    reg [5:0] word;
    reg [3:0] word_acc;
    reg hblank;
    reg dwt_blocked;
    reg dht_blocked;
    reg curt_blocked;

    reg low_res;
    reg low_res_l;
    reg wob;
    reg wob_l;
    reg [15:0] cur_x;
    reg [15:0] cur_x_l;
    reg [15:0] cur_data;
    reg [15:0] cur_data_l;

    wire [8:0] vblank_lines = even_field ? 9'd33 : 9'd34;

    /////////////////  FIFO  //////////////////////////

    (* ramstyle = "M9K, no_rw_check" *) reg [15:0] fifo[16];
    reg [15:0] fifo_q;
    reg [3:0] fifo_wr;
    reg [3:0] fifo_rd;
    reg [4:0] fifo_cnt;

    wire ddr_load = exec & task_cur == DWT & f2 == 4'd8;

    always @(posedge clk) begin
        if (ddr_load) fifo[fifo_wr] <= bus;
        fifo_q <= fifo[fifo_rd];
    end

    /////////////////  TASK FUNCTIONS  ////////////////

    always @(*) begin
        next_mod = 10'd0;
        if ((task_cur == DHT | task_cur == DVT) & f2 == 4'd8) next_mod[0] = even_field;
        if (task_cur == DHT & f2 == 4'd9) next_mod[0] = bus[15];
    end

    /////////////////  PIXELS  ////////////////////////

    // A pixel word with the cursor merged in it
    function [15:0] merge;
        input [15:0] dots;
        input [5:0] col;
        input [15:0] x;
        input [15:0] cursor;
        input white;
        reg [31:0] wide;
        reg [15:0] part;
        begin
            wide = {cursor, 16'd0} >> x[3:0];
            part = 16'd0;
            if (x[15:4] == {6'd0, col}) part = wide[31:16];
            // Without wrapping: -1 hides the cursor
            if ({1'b0, x[15:4]} + 13'd1 == {7'd0, col}) part = wide[15:0];
            merge = white ? dots | part : dots & ~part;
        end
    endfunction

    // A word loaded in an empty buffer is used in the next clock, before it
    // comes out of the RAM
    reg fifo_bypass;
    always @(posedge clk) fifo_bypass <= ddr_load & fifo_cnt == 5'd0;

    wire [15:0] fifo_word = fifo_cnt == 5'd0 ? 16'd0 : fifo_bypass ? bus : fifo_q;

    reg dw_active;
    reg [5:0] dw_word;
    reg [5:0] col;
    reg half;
    reg [15:0] half_word;

    wire word_tick = word_acc >= 4'd11;
    wire [5:0] word_next = word + 6'd1;
    wire visible_end = word_tick & word_next == WORDS_VISIBLE;
    assign line_tick = visible_end;
    wire line_end = word_tick & word_next == WORDS_LINE;
    wire dw_tick = word_tick & dw_active & word_next == dw_word;

    // State after the end of a line, needed in the same cycle
    wire field_end = scanline + 9'd1 >= vblank_lines + LINES_FIELD;
    wire [8:0] scanline_next = field_end ? 9'd0 : scanline + 9'd1;
    wire vblank_next = field_end | scanline_next < vblank_lines;

    wire [4:0] fifo_cnt_pop = fifo_cnt != 5'd0 ? fifo_cnt - 5'd1 : 5'd0;
    wire hblank_now = hblank | visible_end;

    always @(posedge clk) begin
        fb_we <= 1'b0;

        if (exec) begin
            if (ddr_load & ~fifo_cnt[4]) begin
                fifo_wr <= fifo_wr + 4'd1;
                fifo_cnt <= fifo_cnt + 5'd1;
                if (fifo_cnt >= 5'd11) dwt_wake <= 1'b0;
            end
            if (task_cur == CURT & f2 == 4'd8) cur_x <= ~bus;
            if (task_cur == CURT & f2 == 4'd9) cur_data <= bus;
            if (task_cur == DHT & f2 == 4'd9) begin
                low_res <= bus[15];
                wob <= bus[14];
            end

            if (f1 == F1_BLOCK) begin
                case (task_cur)
                    MRT: mrt_wake <= 1'b0;
                    DWT: begin
                        dwt_wake <= 1'b0;
                        dwt_blocked <= 1'b1;
                        if (~dht_blocked) dht_wake <= 1'b1;
                    end
                    CURT: begin
                        curt_wake <= 1'b0;
                        curt_blocked <= 1'b1;
                    end
                    DHT: begin
                        dht_wake <= 1'b0;
                        dwt_wake <= 1'b0;
                        dht_blocked <= 1'b1;
                    end
                    DVT: dvt_wake <= 1'b0;
                    default: ;
                endcase
            end

            // These drop the request as soon as the task runs
            if (task_change) begin
                case (task_next)
                    CURT: curt_wake <= 1'b0;
                    DHT: dht_wake <= 1'b0;
                    DVT: dvt_wake <= 1'b0;
                    default: ;
                endcase
            end
        end

        // Second half of a low resolution word
        if (ph == 3'd3 & half) begin
            half <= 1'b0;
            fb_we <= 1'b1;
            fb_col <= col;
            fb_data <= merge(half_word, col, cur_x_l, cur_data_l, wob_l);
            col <= col + 6'd1;
        end

        if (ph == 3'd7) begin
            // 3 words every 14 microcycles
            word_acc <= word_tick ? word_acc - 4'd11 : word_acc + 4'd3;
            if (word_tick) word <= word_next;

            if (visible_end) begin
                hblank <= 1'b1;
                mrt_wake <= 1'b1;
                if (~curt_blocked) curt_wake <= 1'b1;
                dwt_blocked <= 1'b0;
                dwt_wake <= 1'b0;
            end

            if (line_end) begin
                hblank <= 1'b0;
                word <= 6'd0;
                scanline <= scanline_next;
                if (field_end) begin
                    even_field <= ~even_field;
                    dht_blocked <= 1'b0;
                    curt_blocked <= 1'b0;
                    dvt_wake <= 1'b1;
                    dht_wake <= 1'b1;
                end

                cur_x_l <= cur_x;
                cur_data_l <= cur_data;
                cur_x <= 16'd0;
                cur_data <= 16'd0;
                low_res_l <= low_res;
                wob_l <= wob;

                dwt_wake <= ~(fifo_cnt >= 5'd12 | vblank_next | dht_blocked | dwt_blocked);

                if (~vblank_next) begin
                    dw_active <= 1'b1;
                    dw_word <= low_res ? 6'd4 : 6'd2;
                    fb_line <= {scanline_next - vblank_lines, ~even_field};
                    col <= 6'd0;
                end
            end

            if (dw_tick) begin
                if (fifo_cnt != 5'd0) fifo_rd <= fifo_rd + 4'd1;
                fifo_cnt <= fifo_cnt_pop;
                dwt_wake <= ~(fifo_cnt_pop >= 5'd12 | dht_blocked | (dwt_blocked & ~visible_end));

                fb_we <= 1'b1;
                fb_col <= col;
                col <= col + 6'd1;
                if (low_res_l) begin
                    fb_data <= merge(double_word(fifo_word[15:8]) ^ {16{~wob_l}}, col, cur_x_l, cur_data_l, wob_l);
                    half_word <= double_word(fifo_word[7:0]) ^ {16{~wob_l}};
                    half <= 1'b1;
                end else begin
                    fb_data <= merge(fifo_word ^ {16{~wob_l}}, col, cur_x_l, cur_data_l, wob_l);
                end

                dw_word <= dw_word + (low_res_l ? 6'd2 : 6'd1);
                if (hblank_now) begin
                    dw_active <= 1'b0;
                    fifo_cnt <= 5'd0;
                    fifo_rd <= fifo_wr;
                end
            end
        end

        if (reset) begin
            mrt_wake <= 1'b0;
            dwt_wake <= 1'b0;
            curt_wake <= 1'b0;
            dht_wake <= 1'b0;
            dvt_wake <= 1'b0;
            even_field <= 1'b0;
            scanline <= 9'd0;
            word <= 6'd0;
            word_acc <= 4'd0;
            hblank <= 1'b0;
            dwt_blocked <= 1'b0;
            dht_blocked <= 1'b0;
            curt_blocked <= 1'b0;
            low_res <= 1'b0;
            low_res_l <= 1'b0;
            wob <= 1'b0;
            wob_l <= 1'b0;
            cur_x <= 16'd0;
            cur_x_l <= 16'd0;
            cur_data <= 16'd0;
            cur_data_l <= 16'd0;
            fifo_wr <= 4'd0;
            fifo_rd <= 4'd0;
            fifo_cnt <= 5'd0;
            dw_active <= 1'b0;
            half <= 1'b0;
        end
    end

    function [15:0] double_word;
        input [7:0] d;
        integer i;
        begin
            for (i = 0; i < 8; i = i + 1) begin
                double_word[2*i] = d[i];
                double_word[2*i + 1] = d[i];
            end
        end
    endfunction

endmodule
