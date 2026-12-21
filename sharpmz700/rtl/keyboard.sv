// Matrix of 10 rows of 8 keys. Symbols are in the places of a US keyboard; those that need the
// other shift in the MZ-700 change it while they are pressed. The Japanese keyboard, also of the
// MZ-1500, has some symbols in other places.

module keyboard(
    input clk,
    input reset,
    input japan,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [3:0] row,
    output reg [7:0] keys
);

    reg [7:0] matrix[16];
    reg shift_l;
    reg shift_r;
    reg caps;
    reg force_shift;
    reg force_value;
    reg [8:0] force_code;

    wire [8:0] code = {key_extended, key_code};
    wire pc_shift = shift_l | shift_r;
    wire shift = pc_shift ^ caps;

    // row, bit
    reg [6:0] key;
    reg is_key;
    // shift, row, bit, without and with Shift
    reg [7:0] plain;
    reg [7:0] shifted;
    reg is_symbol;
    wire [7:0] symbol = pc_shift ? shifted : plain;

    always @(*) begin
        is_key = 1'b1;
        case (code)
            9'h05a, 9'h15a: key = {4'd0, 3'd0}; // Enter
            9'h00d: key = {4'd0, 3'd4}; // Tab = ALPHA
            9'h00b: key = {4'd0, 3'd4}; // F6 = ALPHA
            9'h011, 9'h083: key = {4'd0, japan ? 3'd7 : 3'd6}; // left Alt, F7 = GRAPH or kana
            9'h00a: key = {4'd0, japan ? 3'd6 : 3'd3}; // F8 = graphics of the Japanese one
            9'h169: key = {4'd0, 3'd5}; // End = pound
            9'h014, 9'h114: key = {4'd8, 3'd6}; // CTRL
            9'h076: key = {4'd8, 3'd7}; // Esc = BREAK
            9'h005: key = {4'd9, 3'd7}; // F1
            9'h006: key = {4'd9, 3'd6};
            9'h004: key = {4'd9, 3'd5};
            9'h00c: key = {4'd9, 3'd4};
            9'h003: key = {4'd9, 3'd3}; // F5
            9'h029: key = {4'd6, 3'd4}; // space
            9'h16b: key = {4'd7, 3'd2}; // left
            9'h174: key = {4'd7, 3'd3}; // right
            9'h172: key = {4'd7, 3'd4}; // down
            9'h175: key = {4'd7, 3'd5}; // up
            9'h066, 9'h171: key = {4'd7, 3'd6}; // Backspace, Delete = DEL
            9'h170: key = {4'd7, 3'd7}; // INST
            9'h01c: key = {4'd4, 3'd7}; // A
            9'h032: key = {4'd4, 3'd6}; // B
            9'h021: key = {4'd4, 3'd5}; // C
            9'h023: key = {4'd4, 3'd4}; // D
            9'h024: key = {4'd4, 3'd3}; // E
            9'h02b: key = {4'd4, 3'd2}; // F
            9'h034: key = {4'd4, 3'd1}; // G
            9'h033: key = {4'd4, 3'd0}; // H
            9'h043: key = {4'd3, 3'd7}; // I
            9'h03b: key = {4'd3, 3'd6}; // J
            9'h042: key = {4'd3, 3'd5}; // K
            9'h04b: key = {4'd3, 3'd4}; // L
            9'h03a: key = {4'd3, 3'd3}; // M
            9'h031: key = {4'd3, 3'd2}; // N
            9'h044: key = {4'd3, 3'd1}; // O
            9'h04d: key = {4'd3, 3'd0}; // P
            9'h015: key = {4'd2, 3'd7}; // Q
            9'h02d: key = {4'd2, 3'd6}; // R
            9'h01b: key = {4'd2, 3'd5}; // S
            9'h02c: key = {4'd2, 3'd4}; // T
            9'h03c: key = {4'd2, 3'd3}; // U
            9'h02a: key = {4'd2, 3'd2}; // V
            9'h01d: key = {4'd2, 3'd1}; // W
            9'h022: key = {4'd2, 3'd0}; // X
            9'h035: key = {4'd1, 3'd7}; // Y
            9'h01a: key = {4'd1, 3'd6}; // Z
            default: begin
                key = 7'd0;
                is_key = 1'b0;
            end
        endcase

        is_symbol = 1'b1;
        case (code)
            9'h016: {plain, shifted} = {1'b0, 4'd5, 3'd7, 1'b1, 4'd5, 3'd7}; // 1 !
            9'h01e: {plain, shifted} = {1'b0, 4'd5, 3'd6, 1'b0, 4'd1, 3'd5}; // 2 @
            9'h026: {plain, shifted} = {1'b0, 4'd5, 3'd5, 1'b1, 4'd5, 3'd5}; // 3 #
            9'h025: {plain, shifted} = {1'b0, 4'd5, 3'd4, 1'b1, 4'd5, 3'd4}; // 4 $
            9'h02e: {plain, shifted} = {1'b0, 4'd5, 3'd3, 1'b1, 4'd5, 3'd3}; // 5 %
            9'h036: {plain, shifted} = {1'b0, 4'd5, 3'd2, 1'b0, 4'd6, 3'd6}; // 6 up arrow
            9'h03d: {plain, shifted} = {1'b0, 4'd5, 3'd1, 1'b1, 4'd5, 3'd2}; // 7 &
            9'h03e: {plain, shifted} = {1'b0, 4'd5, 3'd0, 1'b1, 4'd0, 3'd1}; // 8 *
            9'h046: {plain, shifted} = {1'b0, 4'd6, 3'd2, 1'b1, 4'd5, 3'd0}; // 9 (
            9'h045: {plain, shifted} = {1'b0, 4'd6, 3'd3, 1'b1, 4'd6, 3'd2}; // 0 )
            9'h04e: {plain, shifted} = {1'b0, 4'd6, 3'd5, 1'b0, 4'd0, 3'd7}; // - _
            9'h055: {plain, shifted} = {1'b1, 4'd6, 3'd5, 1'b1, 4'd0, 3'd2}; // = +
            9'h00e: {plain, shifted} = {1'b1, 4'd1, 3'd5, 1'b1, 4'd6, 3'd6}; // ` ~
            9'h054: {plain, shifted} = {1'b0, 4'd1, 3'd4, 1'b1, 4'd1, 3'd4}; // [ {
            9'h05b: {plain, shifted} = {1'b0, 4'd1, 3'd3, 1'b1, 4'd1, 3'd3}; // ] }
            9'h05d: {plain, shifted} = {1'b0, 4'd6, 3'd7, 1'b1, 4'd6, 3'd7}; // backslash |
            9'h04c: {plain, shifted} = {1'b0, 4'd0, 3'd2, 1'b0, 4'd0, 3'd1}; // ; :
            9'h052: {plain, shifted} = {1'b1, 4'd5, 3'd1, 1'b1, 4'd5, 3'd6}; // ' "
            9'h041: {plain, shifted} = {1'b0, 4'd6, 3'd1, 1'b1, 4'd6, 3'd1}; // , <
            9'h049: {plain, shifted} = {1'b0, 4'd6, 3'd0, 1'b1, 4'd6, 3'd0}; // . >
            9'h04a: {plain, shifted} = {1'b0, 4'd7, 3'd0, 1'b0, 4'd7, 3'd1}; // / ?

            // keypad
            9'h070: {plain, shifted} = {2{1'b0, 4'd6, 3'd3}};
            9'h069: {plain, shifted} = {2{1'b0, 4'd5, 3'd7}};
            9'h072: {plain, shifted} = {2{1'b0, 4'd5, 3'd6}};
            9'h07a: {plain, shifted} = {2{1'b0, 4'd5, 3'd5}};
            9'h06b: {plain, shifted} = {2{1'b0, 4'd5, 3'd4}};
            9'h073: {plain, shifted} = {2{1'b0, 4'd5, 3'd3}};
            9'h074: {plain, shifted} = {2{1'b0, 4'd5, 3'd2}};
            9'h06c: {plain, shifted} = {2{1'b0, 4'd5, 3'd1}};
            9'h075: {plain, shifted} = {2{1'b0, 4'd5, 3'd0}};
            9'h07d: {plain, shifted} = {2{1'b0, 4'd6, 3'd2}};
            9'h071: {plain, shifted} = {2{1'b0, 4'd6, 3'd0}}; // .
            9'h14a: {plain, shifted} = {2{1'b0, 4'd7, 3'd0}}; // /
            9'h07c: {plain, shifted} = {2{1'b1, 4'd0, 3'd1}}; // *
            9'h07b: {plain, shifted} = {2{1'b0, 4'd6, 3'd5}}; // -
            9'h079: {plain, shifted} = {2{1'b1, 4'd0, 3'd2}}; // +
            default: begin
                {plain, shifted} = 16'd0;
                is_symbol = 1'b0;
            end
        endcase

        if (japan) begin
            // row 0, bit 3 is not a key
            case (code)
                9'h036: shifted = {1'b1, 4'd1, 3'd4}; // up arrow
                9'h03e: shifted = {1'b0, 4'd6, 3'd7}; // *
                9'h046: shifted = {1'b0, 4'd1, 3'd4}; // (
                9'h045: shifted = {1'b0, 4'd1, 3'd3}; // )
                9'h04e: shifted = {1'b0, 4'd0, 3'd3};
                9'h055: {plain, shifted} = {1'b0, 4'd0, 3'd5, 1'b0, 4'd6, 3'd6}; // = +
                9'h00e: {plain, shifted} = {1'b0, 4'd0, 3'd3, 1'b1, 4'd1, 3'd3}; // down arrow
                9'h054: {plain, shifted} = {1'b1, 4'd5, 3'd0, 1'b0, 4'd0, 3'd3}; // [
                9'h05b: {plain, shifted} = {1'b1, 4'd6, 3'd2, 1'b0, 4'd0, 3'd3}; // ]
                9'h05d: {plain, shifted} = {1'b1, 4'd6, 3'd5, 1'b1, 4'd6, 3'd7}; // yen
                9'h07c: {plain, shifted} = {2{1'b0, 4'd6, 3'd7}}; // *
                9'h079: {plain, shifted} = {2{1'b0, 4'd6, 3'd6}}; // +
                default: ;
            endcase
        end
    end

    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 16; i = i + 1)
                matrix[i] <= 8'hff;
            {shift_l, shift_r, caps, force_shift} <= 4'd0;
        end else if (key_strobe) begin
            if (is_key)
                matrix[key[6:3]][key[2:0]] <= ~key_pressed;

            if (is_symbol & key_pressed) begin
                // not again when the key repeats and Shift has changed
                if (~(force_shift & force_code == code)) begin
                    matrix[symbol[6:3]][symbol[2:0]] <= 1'b0;
                    if (symbol[7] != shift) begin
                        force_shift <= 1'b1;
                        force_value <= symbol[7];
                        force_code <= code;
                    end
                end
            end else if (is_symbol) begin
                matrix[plain[6:3]][plain[2:0]] <= 1'b1;
                matrix[shifted[6:3]][shifted[2:0]] <= 1'b1;
                if (force_code == code)
                    force_shift <= 1'b0;
            end

            case (code)
                9'h012: shift_l <= key_pressed;
                9'h059: shift_r <= key_pressed;
                9'h058: caps <= caps ^ key_pressed;
                default: ;
            endcase
        end

        keys <= matrix[row] & ~{7'd0, row == 4'd8 & (force_shift ? force_value : shift)};
    end

endmodule
