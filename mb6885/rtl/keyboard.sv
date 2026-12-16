// Matrix of 13 columns of 4 keys. Letters go straight to it; the digits and symbols are
// translated, with the shift they need, so that they are in the places of a US keyboard.
// The ROM only takes a key when the ones before are released, as in the original machine.

module keyboard(
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [3:0] column,
    output reg [7:0] keys,
    output reg break_key
);

    reg [3:0] matrix[16];
    reg shift_l;
    reg shift_r;
    reg normal;
    reg kana;
    reg kana_shift;

    // the last symbol pressed
    reg symbol;
    reg [8:0] symbol_code;
    reg [5:0] symbol_key;
    reg symbol_shift;

    wire shift = shift_l | shift_r;
    wire [8:0] code = {key_extended, key_code};

    reg [6:0] sym; // shift, column, row
    reg is_sym;
    reg [5:0] letter;
    reg is_letter;

    always @(*) begin
        is_sym = 1'b1;
        case (code)
            9'h016: sym = {shift, 4'd0, 2'd3}; // 1 !
            9'h01e: sym = shift ? {1'b0, 4'd10, 2'd2} : {1'b0, 4'd1, 2'd3}; // 2 @
            9'h026: sym = {shift, 4'd2, 2'd3}; // 3 #
            9'h025: sym = {shift, 4'd3, 2'd3}; // 4 $
            9'h02e: sym = {shift, 4'd4, 2'd3}; // 5 %
            9'h036: sym = shift ? {1'b0, 4'd11, 2'd3} : {1'b0, 4'd5, 2'd3}; // 6 ^
            9'h03d: sym = shift ? {1'b1, 4'd5, 2'd3} : {1'b0, 4'd6, 2'd3}; // 7 &
            9'h03e: sym = shift ? {1'b1, 4'd10, 2'd1} : {1'b0, 4'd7, 2'd3}; // 8 *
            9'h046: sym = shift ? {1'b1, 4'd7, 2'd3} : {1'b0, 4'd8, 2'd3}; // 9 (
            9'h045: sym = shift ? {1'b1, 4'd8, 2'd3} : {1'b0, 4'd9, 2'd3}; // 0 )
            9'h04e: sym = shift ? {1'b1, 4'd10, 2'd0} : {1'b0, 4'd10, 2'd3}; // - _
            9'h055: sym = shift ? {1'b1, 4'd9, 2'd1} : {1'b1, 4'd10, 2'd3}; // = +
            9'h04c: sym = shift ? {1'b0, 4'd10, 2'd1} : {1'b0, 4'd9, 2'd1}; // ; :
            9'h052: sym = shift ? {1'b1, 4'd1, 2'd3} : {1'b1, 4'd6, 2'd3}; // ' "
            9'h041: sym = {shift, 4'd7, 2'd0}; // , <
            9'h049: sym = {shift, 4'd8, 2'd0}; // . >
            9'h04a, 9'h14a: sym = {shift, 4'd9, 2'd0}; // / ?
            9'h054: sym = {1'b0, 4'd11, 2'd2}; // [
            9'h05b: sym = {1'b0, 4'd11, 2'd1}; // ]
            9'h05d: sym = {1'b0, 4'd12, 2'd3}; // yen
            9'h175: sym = {1'b1, 4'd10, 2'd2}; // up
            9'h172: sym = {1'b1, 4'd11, 2'd2}; // down
            9'h174: sym = {1'b1, 4'd11, 2'd3}; // right
            9'h16b: sym = {1'b1, 4'd12, 2'd3}; // left
            default: begin
                sym = 7'd0;
                is_sym = 1'b0;
            end
        endcase

        is_letter = 1'b1;
        case (code)
            9'h01a: letter = {4'd0, 2'd0}; // Z
            9'h01c: letter = {4'd0, 2'd1}; // A
            9'h015: letter = {4'd0, 2'd2}; // Q
            9'h022: letter = {4'd1, 2'd0}; // X
            9'h01b: letter = {4'd1, 2'd1}; // S
            9'h01d: letter = {4'd1, 2'd2}; // W
            9'h021: letter = {4'd2, 2'd0}; // C
            9'h023: letter = {4'd2, 2'd1}; // D
            9'h024: letter = {4'd2, 2'd2}; // E
            9'h02a: letter = {4'd3, 2'd0}; // V
            9'h02b: letter = {4'd3, 2'd1}; // F
            9'h02d: letter = {4'd3, 2'd2}; // R
            9'h032: letter = {4'd4, 2'd0}; // B
            9'h034: letter = {4'd4, 2'd1}; // G
            9'h02c: letter = {4'd4, 2'd2}; // T
            9'h031: letter = {4'd5, 2'd0}; // N
            9'h033: letter = {4'd5, 2'd1}; // H
            9'h035: letter = {4'd5, 2'd2}; // Y
            9'h03a: letter = {4'd6, 2'd0}; // M
            9'h03b: letter = {4'd6, 2'd1}; // J
            9'h03c: letter = {4'd6, 2'd2}; // U
            9'h042: letter = {4'd7, 2'd1}; // K
            9'h043: letter = {4'd7, 2'd2}; // I
            9'h04b: letter = {4'd8, 2'd1}; // L
            9'h044: letter = {4'd8, 2'd2}; // O
            9'h04d: letter = {4'd9, 2'd2}; // P
            9'h029: letter = {4'd11, 2'd0}; // space
            9'h05a, 9'h15a: letter = {4'd12, 2'd1}; // enter
            9'h066: letter = {4'd12, 2'd2}; // backspace
            default: begin
                letter = 6'd0;
                is_letter = 1'b0;
            end
        endcase
    end

    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 16; i = i + 1)
                matrix[i] <= 4'b1111;
            {shift_l, shift_r, normal, kana, kana_shift, symbol, break_key} <= 7'd0;
        end else if (key_strobe) begin
            if (is_letter)
                matrix[letter[5:2]][letter[1:0]] <= ~key_pressed;
            if (is_sym & key_pressed) begin
                // not again when the key repeats and the shift has changed
                if (~symbol | symbol_code != code) begin
                    symbol <= 1'b1;
                    symbol_code <= code;
                    {symbol_shift, symbol_key} <= sym;
                end
            end else if (symbol_code == code) begin
                symbol <= 1'b0;
            end
            case (code)
                9'h012: shift_l <= key_pressed;
                9'h059: shift_r <= key_pressed;
                9'h014: normal <= key_pressed; // left Ctrl
                9'h114: kana <= key_pressed; // right Ctrl
                9'h011: kana_shift <= key_pressed; // left Alt
                9'h076: break_key <= key_pressed; // Esc
                default: ;
            endcase
        end

        keys[3:0] <= matrix[column] & ~(symbol & symbol_key[5:2] == column ? 4'd1 << symbol_key[1:0] : 4'd0);
        keys[7:4] <= ~{kana, kana_shift, symbol ? symbol_shift : shift, normal};
    end

endmodule
