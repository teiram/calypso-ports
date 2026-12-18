// Matrix of 14 rows of 8 keys. Symbols are in the places of a US keyboard; those that need the
// other shift in the computer change it while they are pressed.

module keyboard(
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [4:0] row, // without bit 4, all of them
    output reg [7:0] keys,
    output break_n
);

    reg [7:0] matrix[16];
    reg shift_l;
    reg shift_r;
    reg force_shift;
    reg force_value;
    reg [8:0] force_code;

    wire [8:0] code = {key_extended, key_code};
    wire shift = shift_l | shift_r;

    // row, bit
    reg [6:0] key;
    reg is_key;
    // shift, row, bit, without and with Shift
    reg [7:0] plain;
    reg [7:0] shifted;
    reg is_symbol;
    wire [7:0] symbol = shift ? shifted : plain;

    always @(*) begin
        is_key = 1'b1;
        case (code)
            9'h005: key = {4'd0, 3'd0}; // F1
            9'h006: key = {4'd0, 3'd1}; // F2
            9'h004: key = {4'd0, 3'd2}; // F3
            9'h00c: key = {4'd0, 3'd3}; // F4
            9'h003: key = {4'd0, 3'd4}; // F5
            9'h00b: key = {4'd0, 3'd5}; // F6
            9'h083: key = {4'd0, 3'd6}; // F7
            9'h00a: key = {4'd0, 3'd7}; // F8
            9'h001: key = {4'd1, 3'd0}; // F9
            9'h009: key = {4'd1, 3'd1}; // F10
            9'h075: key = {4'd1, 3'd2}; // keypad 8
            9'h07d: key = {4'd1, 3'd3}; // 9
            9'h07c: key = {4'd1, 3'd4}; // * = 00
            9'h071: key = {4'd1, 3'd5}; // .
            9'h079: key = {4'd1, 3'd6}; // +
            9'h07b: key = {4'd1, 3'd7}; // -
            9'h070: key = {4'd2, 3'd0}; // 0
            9'h069: key = {4'd2, 3'd1}; // 1
            9'h072: key = {4'd2, 3'd2}; // 2
            9'h07a: key = {4'd2, 3'd3}; // 3
            9'h06b: key = {4'd2, 3'd4}; // 4
            9'h073: key = {4'd2, 3'd5}; // 5
            9'h074: key = {4'd2, 3'd6}; // 6
            9'h06c: key = {4'd2, 3'd7}; // 7
            9'h00d: key = {4'd3, 3'd0}; // Tab
            9'h029: key = {4'd3, 3'd1}; // space
            9'h05a: key = {4'd3, 3'd2}; // Enter = CR
            9'h15a: key = {4'd3, 3'd2}; // keypad Enter = ENT
            9'h175: key = {4'd3, 3'd3}; // up
            9'h172: key = {4'd3, 3'd4}; // down
            9'h16b: key = {4'd3, 3'd5}; // left
            9'h174: key = {4'd3, 3'd6}; // right
            9'h076: key = {4'd3, 3'd7}; // Esc = BREAK
            9'h01c: key = {4'd4, 3'd1}; // A
            9'h032: key = {4'd4, 3'd2}; // B
            9'h021: key = {4'd4, 3'd3}; // C
            9'h023: key = {4'd4, 3'd4}; // D
            9'h024: key = {4'd4, 3'd5}; // E
            9'h02b: key = {4'd4, 3'd6}; // F
            9'h034: key = {4'd4, 3'd7}; // G
            9'h033: key = {4'd5, 3'd0}; // H
            9'h043: key = {4'd5, 3'd1}; // I
            9'h03b: key = {4'd5, 3'd2}; // J
            9'h042: key = {4'd5, 3'd3}; // K
            9'h04b: key = {4'd5, 3'd4}; // L
            9'h03a: key = {4'd5, 3'd5}; // M
            9'h031: key = {4'd5, 3'd6}; // N
            9'h044: key = {4'd5, 3'd7}; // O
            9'h04d: key = {4'd6, 3'd0}; // P
            9'h015: key = {4'd6, 3'd1}; // Q
            9'h02d: key = {4'd6, 3'd2}; // R
            9'h01b: key = {4'd6, 3'd3}; // S
            9'h02c: key = {4'd6, 3'd4}; // T
            9'h03c: key = {4'd6, 3'd5}; // U
            9'h02a: key = {4'd6, 3'd6}; // V
            9'h01d: key = {4'd6, 3'd7}; // W
            9'h022: key = {4'd7, 3'd0}; // X
            9'h035: key = {4'd7, 3'd1}; // Y
            9'h01a: key = {4'd7, 3'd2}; // Z
            9'h16c: key = {4'd10, 3'd2}; // Home = CLR HOME
            9'h011: key = {4'd11, 3'd0}; // left Alt = GRPH
            9'h058: key = {4'd11, 3'd1}; // Caps Lock = SFT LOCK
            9'h111: key = {4'd11, 3'd3}; // right Alt = RVS
            default: begin
                key = 7'd0;
                is_key = 1'b0;
            end
        endcase

        is_symbol = 1'b1;
        case (code)
            9'h016: {plain, shifted} = {1'b0, 4'd8, 3'd1, 1'b1, 4'd8, 3'd1}; // 1 !
            9'h01e: {plain, shifted} = {1'b0, 4'd8, 3'd2, 1'b0, 4'd9, 3'd5}; // 2 @
            9'h026: {plain, shifted} = {1'b0, 4'd8, 3'd3, 1'b1, 4'd8, 3'd3}; // 3 #
            9'h025: {plain, shifted} = {1'b0, 4'd8, 3'd4, 1'b1, 4'd8, 3'd4}; // 4 $
            9'h02e: {plain, shifted} = {1'b0, 4'd8, 3'd5, 1'b1, 4'd8, 3'd5}; // 5 %
            9'h036: {plain, shifted} = {1'b0, 4'd8, 3'd6, 1'b0, 4'd7, 3'd3}; // 6 ^
            9'h03d: {plain, shifted} = {1'b0, 4'd8, 3'd7, 1'b1, 4'd8, 3'd6}; // 7 &
            9'h03e: {plain, shifted} = {1'b0, 4'd9, 3'd0, 1'b1, 4'd9, 3'd2}; // 8 *
            9'h046: {plain, shifted} = {1'b0, 4'd9, 3'd1, 1'b1, 4'd9, 3'd0}; // 9 (
            9'h045: {plain, shifted} = {1'b0, 4'd8, 3'd0, 1'b1, 4'd9, 3'd1}; // 0 )
            9'h04e: {plain, shifted} = {1'b0, 4'd9, 3'd4, 1'b1, 4'd8, 3'd0}; // - _
            9'h055: {plain, shifted} = {1'b1, 4'd9, 3'd4, 1'b1, 4'd9, 3'd3}; // = +
            9'h00e: {plain, shifted} = {1'b1, 4'd9, 3'd5, 1'b1, 4'd7, 3'd3}; // ` ~
            9'h054: {plain, shifted} = {1'b0, 4'd9, 3'd6, 1'b1, 4'd9, 3'd6}; // [ {
            9'h05b: {plain, shifted} = {1'b0, 4'd10, 3'd0, 1'b1, 4'd10, 3'd0}; // ] }
            9'h05d: {plain, shifted} = {1'b0, 4'd7, 3'd4, 1'b1, 4'd7, 3'd4}; // backslash |
            9'h04c: {plain, shifted} = {1'b0, 4'd9, 3'd3, 1'b0, 4'd9, 3'd2}; // ; :
            9'h052: {plain, shifted} = {1'b1, 4'd8, 3'd7, 1'b1, 4'd8, 3'd2}; // ' "
            9'h041: {plain, shifted} = {1'b0, 4'd7, 3'd7, 1'b1, 4'd7, 3'd7}; // , <
            9'h049: {plain, shifted} = {1'b0, 4'd7, 3'd6, 1'b1, 4'd7, 3'd6}; // . >
            9'h04a: {plain, shifted} = {1'b0, 4'd4, 3'd0, 1'b0, 4'd7, 3'd5}; // / ?
            9'h14a: {plain, shifted} = {1'b0, 4'd4, 3'd0, 1'b0, 4'd4, 3'd0}; // keypad /
            9'h066: {plain, shifted} = {1'b0, 4'd10, 3'd3, 1'b1, 4'd10, 3'd3}; // Backspace = DEL, INST
            9'h171: {plain, shifted} = {1'b0, 4'd10, 3'd3, 1'b0, 4'd10, 3'd3}; // Delete = DEL
            9'h170: {plain, shifted} = {1'b1, 4'd10, 3'd3, 1'b1, 4'd10, 3'd3}; // Insert = INST
            default: begin
                {plain, shifted} = 16'd0;
                is_symbol = 1'b0;
            end
        endcase
    end

    wire shift_key = force_shift ? force_value : shift;
    reg [7:0] any;

    assign break_n = matrix[3][7];

    integer i;
    always @(*) begin
        any = {5'h1f, ~shift_key, 2'b11};
        for (i = 0; i < 14; i = i + 1)
            any = any & matrix[i];
    end

    integer j;
    always @(posedge clk) begin
        if (reset) begin
            for (j = 0; j < 16; j = j + 1)
                matrix[j] <= 8'hff;
            {shift_l, shift_r, force_shift} <= 3'd0;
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
                default: ;
            endcase
        end

        if (~row[4] | &row[3:0])
            keys <= any;
        else
            keys <= matrix[row[3:0]] & ~{5'd0, row[3:0] == 4'd11 & shift_key, 2'd0};
    end

endmodule
