//============================================================================
//  Screen rotation in the powerpack PSRAM, for scandoubler_rotate.
//
//  Takes the place of scandoubler_sdram on the vidin/vidout ports. The
//  picture is stored already rotated, 8 bits per pixel (3-3-2, or an index with
//  INDEXED, whose palette is outside): a pixel goes
//  to row x, column y, with 512 bytes of the PSRAM for each row and two
//  frames.
//
//  The activity of the PSRAM shows as noise on the analog video, so it is only
//  used in the blanking of the output. To fit there, LINES lines of the picture
//  are collected in a buffer and written as bursts of LINES pixels, while the
//  next ones go to a second buffer.
//
//  clk is the clock of the scandoubler, 16 x the pixel clock.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module rotate_psram #(
    parameter MHZ = 96,
    parameter INDEXED = 0,                  // vidin_d has an index in bits 15:12 and 10:7
    parameter ROWS = 256,                   // pixels in a line of the original picture
    parameter LINES = 8,                    // lines in a block, 8 or 16: less time and twice the memory
    parameter [10:0] START = 11'd32,        // clocks from HBlank to the first access
    parameter [15:0] TEST_GAP = 16'hffff    // clocks between two tests of the chip
)(
    input clk,
    input init,

    output reg present = 1'b0,      // the PSRAM answers
    output reg late = 1'b0,         // a row or a block was not ready in time (one clock)

    input hb,                       // blanking of the output
    input vb,

    input vidin_req,
    input [1:0] vidin_frame,
    input [10:0] vidin_row,
    input [10:0] vidin_col,
    input [15:0] vidin_d,
    output vidin_ack,

    input vidout_req,
    input [10:0] vidout_row,
    input [10:0] vidout_col,
    input [1:0] vidout_frame,
    output reg [15:0] vidout_d,
    output reg vidout_ack = 1'b0,

    // palette for INDEXED: {frame, index}, the colour one clock later
    output [8:0] pal_addr,
    input [15:0] pal_data,

    output PSRAM_CLK,
    inout [3:0] PSRAM_SIO,
    output PSRAM_CE
);

localparam [22:0] TEST_ADDR = 23'h7ffff0;
localparam [63:0] TEST_DATA = 64'h0ff0_3c96_5ac3_96a5;
localparam LB = $clog2(LINES);
localparam WORDS = LINES / 2;               // in a write
localparam AW = $clog2(ROWS * LINES);
localparam BURST = 4 * LINES;               // words in a read, 32 or 64
localparam BB = $clog2(BURST);

// ---- When the PSRAM can be used ----
// In HBlank from START on, ending before the picture: the length of the last HBlank is known. In
// VBlank all the time until the first row of the next picture is asked for.
localparam [12:0] READ_CLOCKS = 13'd66;     // without the data, and the way to the pins
localparam [12:0] WRITE_CLOCKS = 13'd48 + 13'd2 * LINES[12:0];
reg [11:0] hb_cnt = 12'd0;
reg [11:0] hb_len = 12'd0;
reg hb_d = 1'b0;
reg vb_d = 1'b0;
reg vb_free = 1'b0;
reg read_ok = 1'b0;
reg [6:0] next_len = BURST[6:0];         // words of the next read
reg write_ok = 1'b0;
reg req_d = 1'b0;

always @(posedge clk) begin
    hb_d <= hb;
    vb_d <= vb;
    req_d <= vidout_req;
    if (!hb) hb_cnt <= 12'd0;
    else if (hb_cnt != 12'hfff) hb_cnt <= hb_cnt + 1'd1;
    if (hb_d && !hb) hb_len <= hb_cnt;

    if (vb && !vb_d) vb_free <= 1'b1;
    if (!vb || (vidout_req && !req_d)) vb_free <= 1'b0;

    read_ok <= hb && hb_cnt >= START && hb_cnt + READ_CLOCKS + {next_len, 2'b00} < hb_len;
    write_ok <= vb_free || (hb && hb_cnt >= START && hb_cnt + WRITE_CLOCKS < hb_len);
end

// ---- Incoming pixels: bursts of 8 into a block of 8 lines ----
reg [3:0] in_cnt = 4'd0;            // 8 acks and a gap for vidin_req to fall
reg in_ack = 1'b0;
reg in_ack_d = 1'b0;                // the pixel comes one clock after its ack
assign vidin_ack = in_ack;

reg in_buf = 1'b0;                  // buffer being filled
reg in_valid = 1'b0;                // with something in it
reg in_frame;
reg [5:0] in_block;
reg [9:0] in_last;                  // last row in it
reg out_full = 1'b0;                // the other one has to be written to the PSRAM
reg out_frame;
reg [5:0] out_block;
reg [9:0] out_last;
reg out_done = 1'b0;

wire same_block = in_frame == vidin_frame[0] && in_block == vidin_row[8:0] >> LB;
wire in_idle = in_cnt == 4'd0 && !in_ack_d;
wire swap = in_idle && in_valid && !out_full &&
    (in_frame != vidin_frame[0] || (vidin_req && !same_block));

// last column of the picture, for the length of the reads
reg [8:0] col_cur = 9'd0;
reg [8:0] col_max = 9'd255;

always @(posedge clk) begin
    in_ack_d <= in_ack;
    if (out_done) out_full <= 1'b0;

    if (in_cnt != 4'd0) begin
        in_cnt <= in_cnt - 1'd1;
        if (in_cnt == 4'd5) in_ack <= 1'b0;
    end else if (swap) begin
        out_full <= 1'b1;
        out_frame <= in_frame;
        out_block <= in_block;
        out_last <= in_last;
        in_valid <= 1'b0;
        in_buf <= !in_buf;
        if (in_frame != vidin_frame[0]) begin
            col_max <= col_cur;
            col_cur <= 9'd0;
        end
    end else if (vidin_req && present && in_idle && (!in_valid || same_block)) begin
        in_cnt <= 4'd12;
        in_ack <= 1'b1;
        if (!in_valid) in_last <= 10'd0;
        in_valid <= 1'b1;
        in_frame <= vidin_frame[0];
        in_block <= vidin_row[8:0] >> LB;
        if (vidin_row[8:0] > col_cur) col_cur <= vidin_row[8:0];
    end

    if (in_ack_d && vidin_col[9:0] > in_last && vidin_col[9:0] < ROWS)
        in_last <= vidin_col[9:0];

    if (init) begin
        in_valid <= 1'b0;
        out_full <= 1'b0;
    end
end

// even and odd columns, to read two pixels at a time: {row, buffer, column}
(* ramstyle = "M9K, no_rw_check" *) reg [7:0] buf_e [0:ROWS*LINES-1];
(* ramstyle = "M9K, no_rw_check" *) reg [7:0] buf_o [0:ROWS*LINES-1];
wire [9+LB:0] buf_wa = {vidin_col[9:0], in_buf, vidin_row[LB-1:1]};
wire buf_we = in_ack_d && vidin_col[9:0] < ROWS;
wire [7:0] pixel = INDEXED ? {vidin_d[15:12], vidin_d[10:7]} :
    {vidin_d[15:13], vidin_d[10:8], vidin_d[4:3]};
reg [9+LB:0] buf_ra;
reg [15:0] buf_q;
always @(posedge clk) begin
    if (buf_we && !vidin_row[0]) buf_e[buf_wa[AW-1:0]] <= pixel;
    if (buf_we && vidin_row[0]) buf_o[buf_wa[AW-1:0]] <= pixel;
    buf_q <= {buf_o[buf_ra[AW-1:0]], buf_e[buf_ra[AW-1:0]]};
end

// ---- Pixels of the full buffer, ready for the next write ----
reg [9:0] wr_row = 10'd0;
reg [3:0] wr_step = 4'd0;
reg [8*LINES-1:0] wr_data;
reg wr_valid = 1'b0;
reg wr_taken = 1'b0;
always @(posedge clk) begin
    out_done <= 1'b0;
    if (!out_full || out_done) begin
        wr_row <= 10'd0;
        wr_step <= 4'd0;
        wr_valid <= 1'b0;
    end else if (wr_valid) begin
        if (wr_taken) begin
            wr_valid <= 1'b0;
            wr_step <= 4'd0;
            wr_row <= wr_row + 1'd1;
            if (wr_row == out_last) out_done <= 1'b1;
        end
    end else begin
        buf_ra <= {wr_row, !in_buf, wr_step[LB-2:0]};
        wr_step <= wr_step + 1'd1;
        // two clocks from the step to buf_q
        if (wr_step >= 4'd2) wr_data <= {buf_q, wr_data[8*LINES-1:16]};
        if (wr_step == WORDS[3:0] + 4'd1) wr_valid <= 1'b1;
    end
end

// ---- PSRAM accesses ----
typedef enum bit [2:0] {
    ST_TEST_W,
    ST_TEST_R,
    ST_TEST_WAIT,
    ST_RUN
} state_t;

state_t state = ST_TEST_W;
reg [22:0] addr;
reg [8*LINES-1:0] din;
reg [6:0] rlen;
reg rd = 1'b0;
reg we = 1'b0;
wire [15:0] dout;
wire ready;
wire dvalid;

reg [1:0] issued = 2'd0;            // ready takes 3 clocks to fall
wire idle = ready && issued == 2'd0 && !rd && !we;

reg reading = 1'b0;
reg [2:0] settle = 3'd0;            // vidout_req reacts to the last ack
reg rd_frame = 1'b0;                // frame on the screen, from its first row to the next one
reg [9:0] rd_row;
reg [8:0] rd_col;
reg [7:0] rd_odd;
reg [1:0] rd_second = 2'd0;
wire same_row = vidout_row[9:0] == rd_row;
wire [8:0] left = col_max - vidout_col[8:0];
wire long_read = vidout_col[8:0] > col_max || left[8:1] >= BURST[7:0] - vidout_col[BB:1];

function [15:0] rgb565(input [7:0] p);
    rgb565 = {p[7:5], p[7:6], p[4:2], p[4:2], p[1:0], p[1], p[1:0]};
endfunction

// from a byte to its colour, two clocks
reg px_valid = 1'b0;
reg [7:0] px;
reg [8:0] px_col;
reg px2_valid = 1'b0;
reg [15:0] px2_rgb;
reg [8:0] px2_col;
assign pal_addr = {rd_frame, px};

always @(posedge clk) next_len <= long_read ? BURST[6:0] - vidout_col[BB:1] : left[7:1] + 7'd1;

reg [1:0] test_word;
reg test_ok;
reg [1:0] test_passes = 2'd0;
reg [15:0] test_wait;
wire [63:0] test_data = TEST_DATA ^ {64{test_passes[0]}};

always @(posedge clk) begin
    rd <= 1'b0;
    we <= 1'b0;
    wr_taken <= 1'b0;
    vidout_ack <= 1'b0;
    if (rd || we) issued <= 2'd3;
    else if (issued != 2'd0) issued <= issued - 1'd1;
    if (settle != 3'd0) settle <= settle - 1'd1;

    if (vb && vidout_req && !req_d) rd_frame <= vidout_frame[0];

    late <= state == ST_RUN && ((hb_d && !hb && !vb && vidout_req) ||
        (vidin_req && in_idle && in_valid && !same_block && out_full));

    case (state)
    // the chip must return what was written, 4 times in a row
    ST_TEST_W: if (idle) begin
        addr <= TEST_ADDR;
        din <= {(LINES/8){test_data}};
        we <= 1'b1;
        state <= ST_TEST_R;
    end
    ST_TEST_R: if (idle) begin
        addr <= TEST_ADDR;
        rlen <= 7'd4;
        rd <= 1'b1;
        test_word <= 2'd0;
        test_ok <= 1'b1;
        test_wait <= TEST_GAP;
        state <= ST_TEST_WAIT;
    end
    ST_TEST_WAIT: begin
        test_wait <= test_wait - 1'd1;
        if (dvalid) begin
            test_word <= test_word + 1'd1;
            if (dout != test_data[16*test_word +: 16]) test_ok <= 1'b0;
        end
        if (test_wait == 16'd0) begin
            test_passes <= test_ok ? test_passes + 1'd1 : 2'd0;
            present <= test_ok && test_passes == 2'd3;
            state <= test_ok && test_passes == 2'd3 ? ST_RUN : ST_TEST_W;
        end
    end

    default: begin
        // two pixels in each word, the second one when vidout_col has moved
        rd_second <= {rd_second[0], 1'b0};
        px_valid <= 1'b0;
        px2_valid <= px_valid;
        px2_rgb <= rgb565(px);
        px2_col <= px_col;
        vidout_d <= INDEXED ? pal_data : px2_rgb;
        // words of a row that isn't wanted any more are dropped
        vidout_ack <= px2_valid && same_row && vidout_col == {2'b00, px2_col};
        if (rd_second[1]) begin
            px <= rd_odd;
            px_valid <= 1'b1;
            px_col <= rd_col;
            rd_col <= rd_col + 1'd1;
        end
        if (reading) begin
            if (dvalid) begin
                px <= dout[7:0];
                px_valid <= 1'b1;
                px_col <= rd_col;
                rd_odd <= dout[15:8];
                rd_second <= 2'b01;
                rd_col <= rd_col + 1'd1;
            end
            if (idle && !dvalid && rd_second == 2'd0 && !px_valid && !px2_valid) begin
                reading <= 1'b0;
                settle <= 3'd4;
            end
        end else if (idle && !wr_taken) begin
            // the end of a picture is written before its first row is read
            if (vidout_req && req_d && settle == 3'd0 && read_ok && !(vb && (out_full || in_valid))) begin
                addr <= {3'b000, rd_frame, vidout_row[9:0], vidout_col[8:1], 1'b0};
                rlen <= next_len;
                rd <= 1'b1;
                reading <= 1'b1;
                rd_row <= vidout_row[9:0];
                rd_col <= {vidout_col[8:1], 1'b0};
            end else if (wr_valid && write_ok) begin
                addr <= {3'b000, out_frame, wr_row, 9'({3'd0, out_block} << LB)};
                din <= wr_data;
                we <= 1'b1;
                wr_taken <= 1'b1;
            end
        end
    end
    endcase

    if (init) begin
        state <= ST_TEST_W;
        present <= 1'b0;
        reading <= 1'b0;
        test_passes <= 2'd0;
    end
end

psram #(
    .MHZ(MHZ),
    .MAX_BURST(BURST),
    .WR_WORDS(WORDS),
    .STOP_CLK(1)
) psram (
    .clk(clk),
    .init(init),
    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),
    .addr(addr),
    .din(din),
    .dout(dout),
    .wtbt(2'b11),
    .rd(rd),
    .we(we),
    .ready(ready),
    .rlen(rlen),
    .dvalid(dvalid)
);

endmodule
