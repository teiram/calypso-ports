// Plays TAP and GTP files into the tape input, at the speed of the original. The tape only
// advances while the Z80 listens to it, so the file can be chosen before or after typing OLD.

module tape_player(
    input clk,
    input rewind,

    input download,
    input wr,
    input [26:0] addr,
    input [7:0] din,

    // the Z80 is reading the tape input, or any key
    input tape_rd,
    input kbd_rd,

    output reg loaded,
    output playing,
    output reg tape_n
);

    // A bit takes 8 steps: a pulse at the first one, and another at the fifth if it is a 1
    localparam STEP = 18'd18400;
    localparam GAP = 18'd208000;
    localparam LEADER = 5'd16;

    localparam S_HEADER = 2'd0;
    localparam S_BLOCK = 2'd1;
    localparam S_DATA = 2'd2;

    (* ramstyle = "M9K" *) reg [7:0] buffer[16384];
    reg [7:0] data;
    reg [14:0] size;
    reg [14:0] pos;
    reg old_download;

    always @(posedge clk) begin
        if (wr & ~|addr[26:14])
            buffer[addr[13:0]] <= din;
        data <= buffer[pos[13:0]];
    end

    always @(posedge clk) begin
        old_download <= download;
        if (download & ~old_download) begin
            loaded <= 1'b0;
            size <= 15'd0;
        end else if (wr & ~|addr[26:14]) begin
            size <= addr[14:0] + 15'd1;
        end
        if (~download & old_download)
            loaded <= |size;
    end

    // The loaders poll the tape input alone, the keyboard scan goes through all the keys
    reg [2:0] polls;
    reg [16:0] motor_cnt;
    reg old_kbd_rd;
    wire motor = |motor_cnt;

    always @(posedge clk) begin
        old_kbd_rd <= kbd_rd;
        if (motor)
            motor_cnt <= motor_cnt - 17'd1;
        if (kbd_rd & ~old_kbd_rd) begin
            if (~tape_rd)
                polls <= 3'd0;
            else if (~&polls)
                polls <= polls + 3'd1;
            else
                motor_cnt <= 17'h1ffff;
        end
    end

    reg [1:0] state;
    reg [1:0] settle;
    reg [2:0] header_cnt;
    reg [39:0] header;
    reg [14:0] block_end;
    reg [4:0] leader;
    reg [2:0] bit_cnt;
    reg [2:0] step;
    reg gap;
    reg [17:0] timer;

    wire [7:0] block_type = header[7:0];
    wire [31:0] block_len = header[39:8];
    wire [15:0] next_block = {1'b0, pos} + block_len[15:0];
    wire beyond = |block_len[31:15] | next_block > {1'b0, size};
    wire [7:0] cur_byte = |leader ? 8'h00 : data;

    assign playing = loaded & motor & state == S_DATA;

    always @(posedge clk) begin
        // the buffer takes two clocks to answer
        settle <= {settle[0], 1'b1};
        tape_n <= ~(playing & ~gap & (step == 3'd0 | (step == 3'd4 & cur_byte[bit_cnt])));

        if (rewind | ~loaded) begin
            state <= S_HEADER;
            settle <= 2'd0;
            header_cnt <= 3'd0;
            pos <= 15'd0;
        end else begin
            case (state)
                S_HEADER:
                    if (pos >= size) begin
                        pos <= 15'd0;
                        settle <= 2'd0;
                        header_cnt <= 3'd0;
                    end else if (settle[1]) begin
                        header <= {data, header[39:8]};
                        pos <= pos + 15'd1;
                        settle <= 2'd0;
                        header_cnt <= header_cnt + 3'd1;
                        if (header_cnt == 3'd4)
                            state <= S_BLOCK;
                    end

                S_BLOCK: begin
                    header_cnt <= 3'd0;
                    settle <= 2'd0;
                    bit_cnt <= 3'd0;
                    step <= 3'd0;
                    gap <= 1'b0;
                    timer <= 18'd0;
                    if (header == 40'd0 | block_type == 8'ha5) begin
                        // TAP, the bytes of the tape without headers
                        pos <= pos - 15'd5;
                        block_end <= size;
                        leader <= 5'd0;
                        state <= S_DATA;
                    end else if (block_type == 8'h00 & |block_len) begin
                        // GTP standard block
                        block_end <= beyond ? size : next_block[14:0];
                        leader <= LEADER;
                        state <= S_DATA;
                    end else begin
                        // name and other blocks
                        pos <= beyond ? size : next_block[14:0];
                        state <= S_HEADER;
                    end
                end

                S_DATA:
                    if (pos >= block_end) begin
                        settle <= 2'd0;
                        state <= S_HEADER;
                    end else if (motor & settle[1]) begin
                        timer <= timer + 18'd1;
                        if (gap) begin
                            if (timer == GAP - 18'd1) begin
                                timer <= 18'd0;
                                gap <= 1'b0;
                                settle <= 2'd0;
                                if (|leader)
                                    leader <= leader - 5'd1;
                                else
                                    pos <= pos + 15'd1;
                            end
                        end else if (timer == STEP - 18'd1) begin
                            timer <= 18'd0;
                            step <= step + 3'd1;
                            if (&step) begin
                                bit_cnt <= bit_cnt + 3'd1;
                                gap <= &bit_cnt;
                            end
                        end
                    end

                default:
                    state <= S_HEADER;
            endcase
        end
    end

endmodule
