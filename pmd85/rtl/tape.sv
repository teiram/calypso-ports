// Tape recorder. PTP files are blocks with their length, anything else is the bytes of a single
// tape. Each bit is a period of 1200 Hz, 1 = low and high, 0 = high and low, in bytes with a
// start and two stop bits.

module tape #(
    parameter CLK_HZ = 36_857_143
) (
    input clk,
    input reset,

    input download,
    input wr,
    input [7:0] din,

    input rewind,
    input always_on,
    input poll, // the computer looks at the tape
    input keyboard, // or at the keyboard

    output reg load_wr,
    output reg [22:0] load_addr,
    output reg [7:0] load_din,

    output reg mem_rd,
    output [22:0] mem_addr,
    input [7:0] mem_dout,
    input mem_valid,

    output playing,
    output reg level
);

    localparam BASE = 23'h100000;
    localparam LIMIT = 23'h700000;
    localparam HALF = CLK_HZ/2400;
    localparam MS = CLK_HZ/1000;

    localparam PILOT = 12'd2400;
    localparam PAUSE = 12'd1200;
    localparam RESUME = 12'd8;

    /////////////////  FILE  /////////////////

    reg old_download;
    reg [22:0] size;
    reg raw;

    always @(posedge clk) begin
        old_download <= download;
        load_wr <= 1'b0;
        if (download & ~old_download) begin
            size <= 23'd0;
            raw <= 1'b1;
        end else if (download & wr & size < LIMIT) begin
            load_wr <= 1'b1;
            load_addr <= BASE + size;
            load_din <= din;
            size <= size + 23'd1;
            if (size < 23'd2 & din != 8'hff)
                raw <= 1'b0;
        end
    end

    /////////////////  MOTOR  /////////////////

    // The tape runs while the computer waits for it, so there is no need to stop it
    // between the blocks. The monitor polls the same port when it waits for a key.
    reg [5:0] kb_ms;
    reg [15:0] ms_cnt;
    reg [15:0] idle;
    wire listening = always_on | (idle < MS & kb_ms == 6'd0);

    always @(posedge clk) begin
        if (reset) begin
            idle <= MS;
            kb_ms <= 6'd0;
            ms_cnt <= 16'd0;
        end else begin
            idle <= poll ? 16'd0 : idle < MS ? idle + 16'd1 : idle;
            ms_cnt <= ms_cnt == MS - 1 ? 16'd0 : ms_cnt + 16'd1;
            if (keyboard)
                kb_ms <= 6'd20;
            else if (ms_cnt == 16'd0 & kb_ms != 6'd0)
                kb_ms <= kb_ms - 6'd1;
        end
    end

    /////////////////  PLAYER  /////////////////

    localparam S_ONES = 3'd0;
    localparam S_LEN_LO = 3'd1;
    localparam S_LEN_HI = 3'd2;
    localparam S_BYTE = 3'd3;
    localparam S_BITS = 3'd4;

    reg [2:0] state;
    reg [22:0] pos;
    reg [15:0] left;
    reg asked;
    reg [11:0] ones;
    reg [11:0] ones_len;
    reg held;
    reg block; // a block starts after the ones

    reg [13:0] timer;
    reg half;
    reg bit_now;
    reg [10:0] frame;
    reg [3:0] bits;

    // the header of a raw tape ends 15 bytes after the marks
    reg [3:0] marks;
    reg [3:0] header;

    wire bit_end = half & timer == HALF - 1;
    wire stopped = pos >= size & state != S_BITS;

    assign mem_addr = BASE + pos;
    assign playing = ~stopped & ~download & (listening | state == S_BITS);
    wire running = state == S_BITS | (state == S_ONES & listening);

    always @(posedge clk) begin
        mem_rd <= 1'b0;

        if (download | rewind | reset) begin
            state <= S_ONES;
            pos <= 23'd0;
            asked <= 1'b0;
            ones <= PILOT;
            ones_len <= PILOT;
            held <= 1'b0;
            block <= 1'b1;
            timer <= 14'd0;
            half <= 1'b0;
            bit_now <= 1'b1;
            marks <= 4'd0;
            header <= 4'd0;
        end else if (~stopped) begin
            if (running) begin
                level <= bit_now ^ ~half;
                timer <= timer == HALF - 1 ? 14'd0 : timer + 14'd1;
                half <= half ^ (timer == HALF - 1);
            end

            case (state)
                S_ONES: begin
                    held <= ~listening;
                    // the ones start again after a stop
                    if (held & listening) begin
                        ones <= ones_len;
                    end else if (listening & bit_end) begin
                        ones <= ones - 12'd1;
                        if (ones == 12'd1) begin
                            block <= 1'b0;
                            state <= block & ~raw ? S_LEN_LO : S_BYTE;
                        end
                    end
                end

                S_LEN_LO, S_LEN_HI, S_BYTE: begin
                    if (~asked) begin
                        mem_rd <= 1'b1;
                        asked <= 1'b1;
                    end else if (mem_valid) begin
                        asked <= 1'b0;
                        pos <= pos + 23'd1;
                        if (state == S_LEN_LO) begin
                            left[7:0] <= mem_dout;
                            state <= S_LEN_HI;
                        end else if (state == S_LEN_HI) begin
                            left[15:8] <= mem_dout;
                            state <= S_BYTE;
                            if ({mem_dout, left[7:0]} == 16'd0) begin
                                state <= S_LEN_LO;
                            end
                        end else begin
                            left <= left - 16'd1;
                            bit_now <= 1'b0;
                            frame <= {1'b1, 1'b1, 1'b1, mem_dout};
                            bits <= 4'd10;
                            state <= S_BITS;
                            if (header != 4'd0)
                                header <= header - 4'd1;
                            if (mem_dout == 8'h55) begin
                                if (marks != 4'd15)
                                    marks <= marks + 4'd1;
                            end else begin
                                marks <= 4'd0;
                                if (marks >= 4'd8 & pos < 23'd64)
                                    header <= 4'd15;
                            end
                        end
                    end
                end

                default:
                    if (bit_end) begin
                        bits <= bits - 4'd1;
                        bit_now <= frame[0];
                        frame <= {1'b1, frame[10:1]};
                        if (bits == 4'd0) begin
                            bit_now <= 1'b1;
                            state <= S_BYTE;
                            if (~raw & left == 16'd0 | raw & header == 4'd1) begin
                                state <= S_ONES;
                                ones <= PAUSE;
                                ones_len <= PAUSE;
                                block <= 1'b1;
                                header <= 4'd0;
                            end else if (~listening) begin
                                state <= S_ONES;
                                ones <= RESUME;
                                ones_len <= RESUME;
                            end
                        end
                    end
            endcase
        end
    end

endmodule
