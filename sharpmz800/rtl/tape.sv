// Tape recorder for MZF files, one or several in a row: a header of 128 bytes and its data.
// Pulse width recording, with the tape marks and the second copy of each block.

module tape #(
    parameter CLK_HZ = 35_500_000
) (
    input clk,
    input reset,

    input download,
    input wr,
    input [7:0] din,

    input rewind,
    input motor,

    output reg load_wr,
    output reg [22:0] load_addr,
    output reg [7:0] load_din,

    output reg mem_rd,
    output [22:0] mem_addr,
    input [7:0] mem_dout,
    input mem_valid,

    output playing,
    output reg stopped, // there is no tape, or its last program has been read
    output reg data
);

    localparam BASE = 23'h100000;
    localparam LIMIT = 23'h700000;

    // microseconds
    localparam SHORT_HIGH = CLK_HZ/1000*240/1000;
    localparam SHORT_LOW = CLK_HZ/1000*264/1000;
    localparam LONG_HIGH = CLK_HZ/1000*464/1000;
    localparam LONG_LOW = CLK_HZ/1000*494/1000;

    /////////////////  FILE  /////////////////

    reg old_download;
    reg [22:0] size;

    initial size = 23'd0;

    always @(posedge clk) begin
        old_download <= download;
        load_wr <= 1'b0;
        if (download & ~old_download) begin
            size <= 23'd0;
        end else if (download & wr & size < LIMIT) begin
            load_wr <= 1'b1;
            load_addr <= BASE + size;
            load_din <= din;
            size <= size + 23'd1;
        end
    end

    /////////////////  PLAYER  /////////////////

    // the pulses of a block, in order
    localparam S_GAP = 4'd0;
    localparam S_MARK_LONG = 4'd1;
    localparam S_MARK_SHORT = 4'd2;
    localparam S_START = 4'd3;
    localparam S_FETCH = 4'd4;
    localparam S_BYTE = 4'd5;
    localparam S_SUM = 4'd6;
    localparam S_END = 4'd7;
    localparam S_AGAIN = 4'd8;

    reg [3:0] state;
    reg [22:0] start; // of the block
    reg [22:0] pos;
    reg [15:0] left;
    reg [15:0] len; // of the data
    reg body; // the block is the data, not the header
    reg second; // copy
    reg asked;
    reg sum_low;
    reg [15:0] sum;

    reg [13:0] count; // pulses
    reg [8:0] shift; // the long pulse that starts each byte, and its bits
    reg [3:0] bits;

    reg [14:0] timer;
    reg low; // half of the pulse
    reg long;
    wire [14:0] limit = long ? (low ? LONG_LOW : LONG_HIGH) : (low ? SHORT_LOW : SHORT_HIGH);
    wire pulse_end = low & timer == limit - 15'd1;

    wire ended = start >= size;
    wire run = motor & ~ended & ~download;
    wire pulses = state != S_FETCH;

    // The whole leader of a new tape, 22000 pulses, would take 11 seconds. The Japanese monitor listens
    // 2 seconds after the start of the motor
    wire [13:0] gap = body ? 14'd3000 : 14'd5000;
    wire [13:0] mark = body ? 14'd20 : 14'd40;
    wire [15:0] block_len = body ? len : 16'd128;
    wire [3:0] ones = {3'd0, mem_dout[0]} + {3'd0, mem_dout[1]} + {3'd0, mem_dout[2]} + {3'd0, mem_dout[3]} +
                      {3'd0, mem_dout[4]} + {3'd0, mem_dout[5]} + {3'd0, mem_dout[6]} + {3'd0, mem_dout[7]};

    assign mem_addr = BASE + pos;
    assign playing = run;

    // the computer stops the motor before the second copy of the last block
    wire all_read = body & left == 16'd0 & pos + 23'd128 > size & ~motor;

    initial stopped = 1'b1;

    always @(posedge clk) begin
        if (reset | download | rewind)
            stopped <= 1'b0;
        else if (ended | all_read)
            stopped <= 1'b1;
    end

    always @(posedge clk) begin
        mem_rd <= 1'b0;

        if (reset | download | rewind) begin
            state <= S_GAP;
            start <= 23'd0;
            pos <= 23'd0;
            body <= 1'b0;
            second <= 1'b0;
            asked <= 1'b0;
            count <= 14'd0;
            timer <= 15'd0;
            low <= 1'b0;
            long <= 1'b0;
            data <= 1'b0;
            sum_low <= 1'b0;
        end else if (run & pulses) begin
            data <= ~low;
            if (timer == limit - 15'd1) begin
                timer <= 15'd0;
                low <= ~low;
            end else begin
                timer <= timer + 15'd1;
            end

            if (pulse_end) begin
                count <= count + 14'd1;
                case (state)
                    S_GAP:
                        if (count == gap - 14'd1) begin
                            state <= S_MARK_LONG;
                            count <= 14'd0;
                            long <= 1'b1;
                        end

                    S_MARK_LONG:
                        if (count == mark - 14'd1) begin
                            state <= S_MARK_SHORT;
                            count <= 14'd0;
                            long <= 1'b0;
                        end

                    S_MARK_SHORT:
                        if (count == mark - 14'd1) begin
                            state <= S_START;
                            long <= 1'b1;
                        end

                    S_START: begin
                        state <= S_FETCH;
                        pos <= start;
                        left <= block_len;
                        sum <= 16'd0;
                        sum_low <= 1'b0;
                    end

                    S_BYTE, S_SUM: begin
                        bits <= bits - 4'd1;
                        shift <= {shift[7:0], 1'b0};
                        long <= shift[7];
                        if (bits == 4'd0) begin
                            if (state == S_BYTE & left != 16'd0) begin
                                state <= S_FETCH;
                            end else if (state == S_BYTE | ~sum_low) begin
                                // the number of ones of the block
                                state <= S_SUM;
                                sum_low <= state == S_SUM;
                                shift <= {1'b1, state == S_SUM ? sum[7:0] : sum[15:8]};
                                bits <= 4'd8;
                                long <= 1'b1;
                            end else begin
                                state <= S_END;
                                long <= 1'b1;
                            end
                        end
                    end

                    S_END: begin
                        count <= 14'd0;
                        long <= 1'b0;
                        second <= ~second;
                        if (~second) begin
                            state <= S_AGAIN;
                        end else begin
                            state <= S_GAP;
                            start <= pos;
                            body <= ~body & len != 16'd0;
                        end
                    end

                    default: // S_AGAIN
                        if (count == 14'd255) begin
                            state <= S_FETCH;
                            pos <= start;
                            left <= block_len;
                            sum <= 16'd0;
                            sum_low <= 1'b0;
                        end
                endcase
            end
        end else if (run) begin
            if (~asked) begin
                mem_rd <= 1'b1;
                asked <= 1'b1;
            end else if (mem_valid) begin
                asked <= 1'b0;
                pos <= pos + 23'd1;
                left <= left - 16'd1;
                sum <= sum + {12'd0, ones};
                shift <= {1'b1, mem_dout};
                bits <= 4'd8;
                long <= 1'b1;
                state <= S_BYTE;
                // the size is in the header, after the name
                if (~body & left == 16'd110)
                    len[7:0] <= mem_dout;
                if (~body & left == 16'd109)
                    len[15:8] <= mem_dout;
            end
        end
    end

endmodule
