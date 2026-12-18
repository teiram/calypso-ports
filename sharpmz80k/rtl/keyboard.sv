// Matrix of 10 rows of 8 keys. Symbols are in the places of a US keyboard; those that need the
// other shift in the computer change it while they are pressed.

module keyboard(
    input clk,
    input reset,
    input model_a,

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
        is_symbol = 1'b1;
        case (model_a)
            1'b0: begin // MZ-80K
                case (code)
                    9'h01c: key = {4'd4, 3'd0}; // A
                    9'h032: key = {4'd6, 3'd2}; // B
                    9'h021: key = {4'd6, 3'd1}; // C
                    9'h023: key = {4'd4, 3'd1}; // D
                    9'h024: key = {4'd2, 3'd1}; // E
                    9'h02b: key = {4'd5, 3'd1}; // F
                    9'h034: key = {4'd4, 3'd2}; // G
                    9'h033: key = {4'd5, 3'd2}; // H
                    9'h043: key = {4'd3, 3'd3}; // I
                    9'h03b: key = {4'd4, 3'd3}; // J
                    9'h042: key = {4'd5, 3'd3}; // K
                    9'h04b: key = {4'd4, 3'd4}; // L
                    9'h03a: key = {4'd6, 3'd3}; // M
                    9'h031: key = {4'd7, 3'd2}; // N
                    9'h044: key = {4'd2, 3'd4}; // O
                    9'h04d: key = {4'd3, 3'd4}; // P
                    9'h015: key = {4'd2, 3'd0}; // Q
                    9'h02d: key = {4'd3, 3'd1}; // R
                    9'h01b: key = {4'd5, 3'd0}; // S
                    9'h02c: key = {4'd2, 3'd2}; // T
                    9'h03c: key = {4'd2, 3'd3}; // U
                    9'h02a: key = {4'd7, 3'd1}; // V
                    9'h01d: key = {4'd3, 3'd0}; // W
                    9'h022: key = {4'd7, 3'd0}; // X
                    9'h035: key = {4'd3, 3'd2}; // Y
                    9'h01a: key = {4'd6, 3'd0}; // Z
                    9'h029: key = {4'd9, 3'd1}; // space
                    9'h05a: key = {4'd8, 3'd4}; // Enter = CR
                    9'h066: key = {4'd8, 3'd1}; // Backspace = DEL
                    9'h16c: key = {4'd9, 3'd0}; // Home = HOME, CLR
                    9'h076: key = {4'd9, 3'd3}; // Esc = BREAK
                    9'h014: key = {4'd6, 3'd5}; // left Ctrl = SML CAP
                    9'h174: key = {4'd8, 3'd3}; // right
                    9'h172: key = {4'd9, 3'd2}; // down
                    9'h069: key = {4'd1, 3'd5}; // G1
                    9'h072: key = {4'd0, 3'd6}; // G2
                    9'h07a: key = {4'd1, 3'd6}; // G3
                    9'h06b: key = {4'd0, 3'd7}; // G4
                    9'h073: key = {4'd1, 3'd7}; // G5
                    9'h074: key = {4'd3, 3'd5}; // G6
                    9'h06c: key = {4'd2, 3'd6}; // G7
                    9'h075: key = {4'd3, 3'd6}; // G8
                    9'h07d: key = {4'd2, 3'd7}; // G9
                    9'h070: key = {4'd3, 3'd7}; // G10
                    9'h005: key = {4'd5, 3'd5}; // F1 = G11
                    9'h006: key = {4'd4, 3'd6}; // F2 = G12
                    9'h004: key = {4'd5, 3'd6}; // F3 = G13
                    9'h00c: key = {4'd4, 3'd7}; // F4 = G14
                    9'h003: key = {4'd5, 3'd7}; // F5 = G15
                    9'h00b: key = {4'd7, 3'd5}; // F6 = G16
                    9'h083: key = {4'd6, 3'd6}; // F7 = G17
                    9'h00a: key = {4'd7, 3'd6}; // F8 = G18
                    9'h001: key = {4'd6, 3'd7}; // F9 = G19
                    9'h009: key = {4'd7, 3'd7}; // F10 = G20
                    9'h15a: key = {4'd9, 3'd5}; // keypad Enter = G21
                    9'h17d: key = {4'd8, 3'd6}; // Page Up = G22
                    9'h071: key = {4'd9, 3'd6}; // keypad . = G23
                    9'h17a: key = {4'd8, 3'd7}; // Page Down = G24
                    9'h169: key = {4'd9, 3'd7}; // End = G25
                    default: begin
                        key = 7'd0;
                        is_key = 1'b0;
                    end
                endcase

                case (code)
                    9'h016: {plain, shifted} = {1'b0, 4'd0, 3'd0, 1'b1, 4'd0, 3'd0}; // 1 !
                    9'h01e: {plain, shifted} = {1'b0, 4'd1, 3'd0, 1'b1, 4'd2, 3'd3}; // 2 @
                    9'h026: {plain, shifted} = {1'b0, 4'd0, 3'd1, 1'b1, 4'd0, 3'd1}; // 3 #
                    9'h025: {plain, shifted} = {1'b0, 4'd1, 3'd1, 1'b1, 4'd1, 3'd1}; // 4 $
                    9'h02e: {plain, shifted} = {1'b0, 4'd0, 3'd2, 1'b1, 4'd0, 3'd2}; // 5 %
                    9'h036: {plain, shifted} = {1'b0, 4'd1, 3'd2, 1'b1, 4'd3, 3'd4}; // 6 up arrow
                    9'h03d: {plain, shifted} = {1'b0, 4'd0, 3'd3, 1'b1, 4'd1, 3'd2}; // 7 &
                    9'h03e: {plain, shifted} = {1'b0, 4'd1, 3'd3, 1'b1, 4'd2, 3'd5}; // 8 *
                    9'h046: {plain, shifted} = {1'b0, 4'd0, 3'd4, 1'b1, 4'd1, 3'd3}; // 9 (
                    9'h045: {plain, shifted} = {1'b0, 4'd1, 3'd4, 1'b1, 4'd0, 3'd4}; // 0 )
                    9'h04e: {plain, shifted} = {1'b0, 4'd0, 3'd5, 1'b0, 4'd0, 3'd5}; // -
                    9'h055: {plain, shifted} = {1'b0, 4'd2, 3'd5, 1'b1, 4'd0, 3'd5}; // = +
                    9'h054: {plain, shifted} = {1'b1, 4'd3, 3'd1, 1'b1, 4'd3, 3'd1}; // [
                    9'h05b: {plain, shifted} = {1'b1, 4'd2, 3'd2, 1'b1, 4'd2, 3'd2}; // ]
                    9'h05d: {plain, shifted} = {1'b1, 4'd3, 3'd2, 1'b1, 4'd3, 3'd2}; // backslash
                    9'h04c: {plain, shifted} = {1'b0, 4'd5, 3'd4, 1'b1, 4'd2, 3'd4}; // ; :
                    9'h052: {plain, shifted} = {1'b1, 4'd0, 3'd3, 1'b1, 4'd1, 3'd0}; // ' "
                    9'h041: {plain, shifted} = {1'b0, 4'd7, 3'd3, 1'b1, 4'd2, 3'd0}; // , <
                    9'h049: {plain, shifted} = {1'b0, 4'd6, 3'd4, 1'b1, 4'd3, 3'd0}; // . >
                    9'h04a: {plain, shifted} = {1'b0, 4'd7, 3'd4, 1'b1, 4'd3, 3'd3}; // / ?
                    9'h00e: {plain, shifted} = {1'b0, 4'd4, 3'd5, 1'b0, 4'd4, 3'd5}; // ` = pound
                    9'h170: {plain, shifted} = {1'b1, 4'd8, 3'd1, 1'b1, 4'd8, 3'd1}; // Insert = INST
                    9'h171: {plain, shifted} = {1'b0, 4'd8, 3'd1, 1'b0, 4'd8, 3'd1}; // Delete = DEL
                    9'h16b: {plain, shifted} = {1'b1, 4'd8, 3'd3, 1'b1, 4'd8, 3'd3}; // left
                    9'h175: {plain, shifted} = {1'b1, 4'd9, 3'd2, 1'b1, 4'd9, 3'd2}; // up
                    default: begin
                        {plain, shifted} = 16'd0;
                        is_symbol = 1'b0;
                    end
                endcase
            end

            default: begin // MZ-80A
                case (code)
                    9'h01c: key = {4'd1, 3'd3}; // A
                    9'h032: key = {4'd3, 3'd0}; // B
                    9'h021: key = {4'd2, 3'd0}; // C
                    9'h023: key = {4'd2, 3'd3}; // D
                    9'h024: key = {4'd2, 3'd4}; // E
                    9'h02b: key = {4'd3, 3'd2}; // F
                    9'h034: key = {4'd3, 3'd3}; // G
                    9'h033: key = {4'd4, 3'd2}; // H
                    9'h043: key = {4'd4, 3'd5}; // I
                    9'h03b: key = {4'd4, 3'd3}; // J
                    9'h042: key = {4'd5, 3'd2}; // K
                    9'h04b: key = {4'd5, 3'd3}; // L
                    9'h03a: key = {4'd5, 3'd0}; // M
                    9'h031: key = {4'd4, 3'd1}; // N
                    9'h044: key = {4'd5, 3'd4}; // O
                    9'h04d: key = {4'd5, 3'd5}; // P
                    9'h015: key = {4'd1, 3'd4}; // Q
                    9'h02d: key = {4'd2, 3'd5}; // R
                    9'h01b: key = {4'd2, 3'd2}; // S
                    9'h02c: key = {4'd3, 3'd4}; // T
                    9'h03c: key = {4'd4, 3'd4}; // U
                    9'h02a: key = {4'd3, 3'd1}; // V
                    9'h01d: key = {4'd1, 3'd5}; // W
                    9'h022: key = {4'd2, 3'd1}; // X
                    9'h035: key = {4'd3, 3'd5}; // Y
                    9'h01a: key = {4'd1, 3'd0}; // Z
                    9'h029: key = {4'd4, 3'd0}; // space
                    9'h05a: key = {4'd7, 3'd3}; // Enter = CR
                    9'h15a: key = {4'd7, 3'd3}; // keypad Enter
                    9'h066: key = {4'd1, 3'd2}; // Backspace = DEL
                    9'h16c: key = {4'd7, 3'd7}; // Home = HOME, CLR
                    9'h076: key = {4'd0, 3'd7}; // Esc = BREAK
                    9'h014: key = {4'd0, 3'd7}; // Ctrl, the same key
                    9'h114: key = {4'd0, 3'd7};
                    9'h00d: key = {4'd0, 3'd1}; // Tab = GRPH
                    9'h011: key = {4'd0, 3'd1}; // left Alt = GRPH
                    9'h174: key = {4'd7, 3'd5}; // right
                    9'h070: key = {4'd8, 3'd0}; // keypad
                    9'h069: key = {4'd8, 3'd2};
                    9'h072: key = {4'd8, 3'd3};
                    9'h07a: key = {4'd9, 3'd2};
                    9'h06b: key = {4'd8, 3'd4};
                    9'h073: key = {4'd8, 3'd5};
                    9'h074: key = {4'd9, 3'd4};
                    9'h06c: key = {4'd8, 3'd6};
                    9'h075: key = {4'd8, 3'd7};
                    9'h07d: key = {4'd9, 3'd6};
                    9'h071: key = {4'd9, 3'd0}; // .
                    9'h07b: key = {4'd9, 3'd5}; // -
                    9'h079: key = {4'd9, 3'd7}; // +
                    default: begin
                        key = 7'd0;
                        is_key = 1'b0;
                    end
                endcase

                case (code)
                    9'h016: {plain, shifted} = {1'b0, 4'd1, 3'd6, 1'b1, 4'd1, 3'd6}; // 1 !
                    9'h01e: {plain, shifted} = {1'b0, 4'd1, 3'd7, 1'b0, 4'd6, 3'd4}; // 2 @
                    9'h026: {plain, shifted} = {1'b0, 4'd2, 3'd6, 1'b1, 4'd2, 3'd6}; // 3 #
                    9'h025: {plain, shifted} = {1'b0, 4'd2, 3'd7, 1'b1, 4'd2, 3'd7}; // 4 $
                    9'h02e: {plain, shifted} = {1'b0, 4'd3, 3'd6, 1'b1, 4'd3, 3'd6}; // 5 %
                    9'h036: {plain, shifted} = {1'b0, 4'd3, 3'd7, 1'b0, 4'd6, 3'd7}; // 6 ^
                    9'h03d: {plain, shifted} = {1'b0, 4'd4, 3'd6, 1'b1, 4'd3, 3'd7}; // 7 &
                    9'h03e: {plain, shifted} = {1'b0, 4'd4, 3'd7, 1'b1, 4'd6, 3'd3}; // 8 *
                    9'h046: {plain, shifted} = {1'b0, 4'd5, 3'd6, 1'b1, 4'd4, 3'd7}; // 9 (
                    9'h045: {plain, shifted} = {1'b0, 4'd5, 3'd7, 1'b1, 4'd5, 3'd6}; // 0 )
                    9'h04e: {plain, shifted} = {1'b0, 4'd6, 3'd6, 1'b1, 4'd5, 3'd7}; // - _
                    9'h055: {plain, shifted} = {1'b1, 4'd6, 3'd6, 1'b1, 4'd6, 3'd2}; // = +
                    9'h00e: {plain, shifted} = {1'b1, 4'd6, 3'd4, 1'b1, 4'd6, 3'd7}; // ` ~
                    9'h054: {plain, shifted} = {1'b0, 4'd6, 3'd5, 1'b1, 4'd6, 3'd5}; // [ {
                    9'h05b: {plain, shifted} = {1'b0, 4'd7, 3'd2, 1'b1, 4'd7, 3'd2}; // ] }
                    9'h05d: {plain, shifted} = {1'b0, 4'd7, 3'd6, 1'b1, 4'd7, 3'd6}; // backslash |
                    9'h04c: {plain, shifted} = {1'b0, 4'd6, 3'd2, 1'b0, 4'd6, 3'd3}; // ; :
                    9'h052: {plain, shifted} = {1'b1, 4'd4, 3'd6, 1'b1, 4'd1, 3'd7}; // ' "
                    9'h041: {plain, shifted} = {1'b0, 4'd5, 3'd1, 1'b1, 4'd5, 3'd1}; // , <
                    9'h049: {plain, shifted} = {1'b0, 4'd6, 3'd0, 1'b1, 4'd6, 3'd0}; // . >
                    9'h04a: {plain, shifted} = {1'b0, 4'd6, 3'd1, 1'b0, 4'd7, 3'd0}; // / ?
                    9'h170: {plain, shifted} = {1'b1, 4'd1, 3'd2, 1'b1, 4'd1, 3'd2}; // Insert = INST
                    9'h171: {plain, shifted} = {1'b0, 4'd1, 3'd2, 1'b0, 4'd1, 3'd2}; // Delete = DEL
                    9'h16b: {plain, shifted} = {1'b1, 4'd7, 3'd5, 1'b1, 4'd7, 3'd5}; // left
                    9'h175: {plain, shifted} = {1'b0, 4'd7, 3'd4, 1'b0, 4'd7, 3'd4}; // up
                    9'h172: {plain, shifted} = {1'b1, 4'd7, 3'd4, 1'b1, 4'd7, 3'd4}; // down
                    default: begin
                        {plain, shifted} = 16'd0;
                        is_symbol = 1'b0;
                    end
                endcase
            end
        endcase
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

        keys <= matrix[row] & ~{7'd0, row == (model_a ? 4'd0 : 4'd8) & (force_shift ? force_value : shift)};
    end

endmodule
