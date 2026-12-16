// Tape recorder. WAV files, and CAS files of 8-bit samples at 9600 Hz, are stored as one bit
// per sample, the sign. The tones of 2400 and 1200 Hz are turned into the 1 and 0 the CPU reads.

module tape #(
    parameter CLK_HZ = 48_285_714
) (
    input clk,
    input reset,

    input download,
    input wr,
    input [7:0] din,

    input rewind,
    input motor,
    input use_line,
    input line_in,

    // one byte per slot
    output reg mem_rd,
    output reg mem_wr,
    output [22:0] mem_addr,
    output reg [7:0] mem_din,
    input [7:0] mem_dout,
    input mem_slot,

    output playing,
    output level,
    output data
);

    // after the memory of the computer
    localparam BASE = 23'h010000;
    localparam LIMIT = 23'h7f0000;

    /////////////////  FILE  /////////////////

    localparam S_RIFF = 3'd0;
    localparam S_CHUNK = 3'd1;
    localparam S_FORMAT = 3'd2;
    localparam S_SKIP = 3'd3;
    localparam S_DATA = 3'd4;

    reg old_download;
    reg [2:0] state;
    reg [31:0] cnt;
    reg [31:0] id;
    reg [31:0] len;
    reg [16:0] rate;
    reg [7:0] frame_len;
    reg wide;
    reg [7:0] frame_pos;
    reg sign;
    reg [7:0] pack;
    reg [2:0] bits;
    reg [22:0] size;
    reg [31:0] chunk;
    reg [22:0] wr_addr;
    wire [31:0] len_even = len + {31'd0, len[0]};

    // the first channel, its high byte when they are of 16 bits
    wire sample_stb = wr & state == S_DATA & frame_pos == {7'd0, wide};
    wire [7:0] sample = {din[7] ^ wide, din[6:0]};
    // noise around the middle does not count
    wire new_sign = sample >= 8'h84 ? 1'b1 : sample <= 8'h7b ? 1'b0 : sign;

    always @(posedge clk) begin
        old_download <= download;
        if (mem_slot)
            mem_wr <= 1'b0;

        if (download & ~old_download) begin
            state <= S_RIFF;
            cnt <= 32'd0;
            rate <= 17'd9600;
            frame_len <= 8'd1;
            wide <= 1'b0;
            frame_pos <= 8'd0;
            sign <= 1'b0;
            bits <= 3'd0;
            size <= 23'd0;
        end else if (download & wr) begin
            cnt <= cnt + 32'd1;
            id <= {id[23:0], din};
            case (state)
                S_RIFF: begin
                    if (cnt == 32'd3 & {id[23:0], din} != "RIFF")
                        state <= S_DATA;
                    if (cnt == 32'd11) begin
                        state <= S_CHUNK;
                        cnt <= 32'd0;
                    end
                end

                S_CHUNK: begin
                    if (cnt >= 32'd4)
                        len <= {din, len[31:8]};
                    if (cnt == 32'd7) begin
                        cnt <= 32'd0;
                        state <= chunk == "data" ? S_DATA : chunk == "fmt " ? S_FORMAT : {din, len[31:8]} == 32'd0 ? S_CHUNK : S_SKIP;
                    end
                end

                S_FORMAT: begin
                    case (cnt)
                        32'd4: rate[7:0] <= din;
                        32'd5: rate[15:8] <= din;
                        32'd6: rate[16] <= din[0];
                        32'd12: frame_len <= din;
                        32'd14: wide <= din[4];
                        default: ;
                    endcase
                    if (cnt + 32'd1 >= len_even) begin
                        cnt <= 32'd0;
                        state <= S_CHUNK;
                    end
                end

                S_SKIP:
                    if (cnt + 32'd1 >= len_even) begin
                        cnt <= 32'd0;
                        state <= S_CHUNK;
                    end

                default:
                    frame_pos <= frame_pos + 8'd1 >= frame_len ? 8'd0 : frame_pos + 8'd1;
            endcase
            if (cnt == 32'd3 & state == S_CHUNK)
                chunk <= {id[23:0], din};
        end

        if (sample_stb & download & size < LIMIT) begin
            sign <= new_sign;
            pack <= {pack[6:0], new_sign};
            bits <= bits + 3'd1;
            if (&bits) begin
                mem_din <= {pack[6:0], new_sign};
                mem_wr <= 1'b1;
                wr_addr <= BASE + size;
                size <= size + 23'd1;
            end
        end
    end

    /////////////////  PLAYER  /////////////////

    reg [25:0] acc;
    reg [22:0] pos;
    reg [2:0] bit_pos;
    reg [7:0] shift;
    reg loaded;
    reg wait_byte;
    wire [26:0] acc_next = {1'b0, acc} + {10'd0, rate};

    assign playing = motor & ~use_line & pos < size & ~download;
    assign mem_addr = mem_wr ? wr_addr : BASE + pos;

    always @(posedge clk) begin
        if (download | rewind | reset) begin
            acc <= 26'd0;
            pos <= 23'd0;
            bit_pos <= 3'd0;
            loaded <= 1'b0;
            mem_rd <= 1'b0;
        end else begin
            if (mem_slot & mem_rd) begin
                mem_rd <= 1'b0;
                loaded <= 1'b1;
                shift <= mem_dout;
            end
            if (playing & ~loaded)
                mem_rd <= ~(mem_slot & mem_rd);
            if (playing & loaded) begin
                if (acc_next >= CLK_HZ) begin
                    acc <= acc_next - CLK_HZ;
                    shift <= {shift[6:0], 1'b0};
                    bit_pos <= bit_pos + 3'd1;
                    if (&bit_pos) begin
                        loaded <= 1'b0;
                        pos <= pos + 23'd1;
                    end
                end else begin
                    acc <= acc_next[25:0];
                end
            end
        end
    end

    /////////////////  TONES  /////////////////

    localparam ONE = CLK_HZ/1_000_000*312;
    localparam SILENCE = CLK_HZ/1_000_000*800;

    reg [2:0] line_s;
    reg held;
    reg [15:0] width;
    reg old_level;
    reg value;

    always @(posedge clk) begin
        line_s <= {line_s[1:0], line_in};
        if (loaded)
            held <= shift[7];
    end

    assign level = use_line ? line_s[2] : held;

    always @(posedge clk) begin
        old_level <= level;
        if (level != old_level) begin
            value <= width < ONE;
            width <= 16'd0;
        end else if (width < SILENCE) begin
            width <= width + 16'd1;
        end else begin
            value <= 1'b0;
        end
    end

    assign data = value;

endmodule
