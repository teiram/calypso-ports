// Matrix of 15 columns of 5 keys, with Shift and STOP apart. Symbols are in the places of a
// US keyboard; those that need the other shift in the PMD 85 change it while they are pressed.

module keyboard(
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [3:0] column,
    output reg [7:0] keys
);

    reg [4:0] matrix[16];
    reg shift_l;
    reg shift_r;
    reg caps;
    reg stop;
    reg force_shift;
    reg force_value;
    reg [8:0] force_code;

    wire [8:0] code = {key_extended, key_code};
    wire pc_shift = shift_l | shift_r;
    wire shift = pc_shift ^ caps;

    // column, row
    reg [6:0] key;
    reg is_key;
    // shift, column, row, without and with Shift
    reg [7:0] plain;
    reg [7:0] shifted;
    reg is_symbol;
    wire [7:0] symbol = pc_shift ? shifted : plain;

    always @(*) begin
        is_key = 1'b1;
        case (code)
            9'h005: key = {4'd0, 3'd0}; // F1 = K0
            9'h006: key = {4'd1, 3'd0};
            9'h004: key = {4'd2, 3'd0};
            9'h00c: key = {4'd3, 3'd0};
            9'h003: key = {4'd4, 3'd0};
            9'h00b: key = {4'd5, 3'd0};
            9'h083: key = {4'd6, 3'd0};
            9'h00a: key = {4'd7, 3'd0};
            9'h001: key = {4'd8, 3'd0};
            9'h009: key = {4'd9, 3'd0};
            9'h078: key = {4'd10, 3'd0}; // F11 = K10
            9'h011: key = {4'd11, 3'd0}; // left Alt = K11
            9'h014, 9'h114: key = {4'd12, 3'd0}; // Ctrl = WRK
            9'h00d: key = {4'd13, 3'd0}; // Tab = C-D
            9'h17d: key = {4'd14, 3'd0}; // Page Up = RCL

            9'h170: key = {4'd12, 3'd1}; // INS
            9'h066: key = {4'd13, 3'd1}; // Backspace = DEL
            9'h17a: key = {4'd14, 3'd1}; // Page Down = CLR
            9'h16b: key = {4'd12, 3'd2}; // left
            9'h16c: key = {4'd13, 3'd2}; // Home
            9'h174: key = {4'd14, 3'd2}; // right
            9'h175: key = {4'd12, 3'd3}; // up = |<-
            9'h169: key = {4'd13, 3'd3}; // END
            9'h172: key = {4'd14, 3'd3}; // down = ->|
            9'h15a: key = {4'd13, 3'd4}; // keypad Enter = left EOL
            9'h05a: key = {4'd14, 3'd4}; // Enter = EOL

            9'h015: key = {4'd0, 3'd2}; // Q
            9'h01d: key = {4'd1, 3'd2}; // W
            9'h024: key = {4'd2, 3'd2}; // E
            9'h02d: key = {4'd3, 3'd2}; // R
            9'h02c: key = {4'd4, 3'd2}; // T
            9'h01a: key = {4'd5, 3'd2}; // Z
            9'h03c: key = {4'd6, 3'd2}; // U
            9'h043: key = {4'd7, 3'd2}; // I
            9'h044: key = {4'd8, 3'd2}; // O
            9'h04d: key = {4'd9, 3'd2}; // P
            9'h01c: key = {4'd0, 3'd3}; // A
            9'h01b: key = {4'd1, 3'd3}; // S
            9'h023: key = {4'd2, 3'd3}; // D
            9'h02b: key = {4'd3, 3'd3}; // F
            9'h034: key = {4'd4, 3'd3}; // G
            9'h033: key = {4'd5, 3'd3}; // H
            9'h03b: key = {4'd6, 3'd3}; // J
            9'h042: key = {4'd7, 3'd3}; // K
            9'h04b: key = {4'd8, 3'd3}; // L
            9'h029: key = {4'd0, 3'd4}; // space
            9'h035: key = {4'd1, 3'd4}; // Y
            9'h022: key = {4'd2, 3'd4}; // X
            9'h021: key = {4'd3, 3'd4}; // C
            9'h02a: key = {4'd4, 3'd4}; // V
            9'h032: key = {4'd5, 3'd4}; // B
            9'h031: key = {4'd6, 3'd4}; // N
            9'h03a: key = {4'd7, 3'd4}; // M
            default: begin
                key = 7'd0;
                is_key = 1'b0;
            end
        endcase

        is_symbol = 1'b1;
        case (code)
            9'h016: {plain, shifted} = {1'b0, 4'd0, 3'd1, 1'b1, 4'd0, 3'd1}; // 1 !
            9'h01e: {plain, shifted} = {1'b0, 4'd1, 3'd1, 1'b0, 4'd10, 3'd2}; // 2 @
            9'h026: {plain, shifted} = {1'b0, 4'd2, 3'd1, 1'b1, 4'd2, 3'd1}; // 3 #
            9'h025: {plain, shifted} = {1'b0, 4'd3, 3'd1, 1'b1, 4'd3, 3'd1}; // 4 $
            9'h02e: {plain, shifted} = {1'b0, 4'd4, 3'd1, 1'b1, 4'd4, 3'd1}; // 5 %
            9'h036: {plain, shifted} = {1'b0, 4'd5, 3'd1, 1'b1, 4'd11, 3'd2}; // 6 ^
            9'h03d: {plain, shifted} = {1'b0, 4'd6, 3'd1, 1'b1, 4'd5, 3'd1}; // 7 &
            9'h03e: {plain, shifted} = {1'b0, 4'd7, 3'd1, 1'b1, 4'd10, 3'd3}; // 8 *
            9'h046: {plain, shifted} = {1'b0, 4'd8, 3'd1, 1'b1, 4'd7, 3'd1}; // 9 (
            9'h045: {plain, shifted} = {1'b0, 4'd9, 3'd1, 1'b1, 4'd8, 3'd1}; // 0 )
            9'h04e: {plain, shifted} = {1'b1, 4'd9, 3'd1, 1'b0, 4'd10, 3'd1}; // - _
            9'h055: {plain, shifted} = {1'b1, 4'd10, 3'd1, 1'b1, 4'd9, 3'd3}; // = +
            9'h00e: {plain, shifted} = {1'b1, 4'd10, 3'd2, 1'b1, 4'd10, 3'd2}; // `
            9'h054: {plain, shifted} = {1'b1, 4'd11, 3'd3, 1'b1, 4'd11, 3'd1}; // [ {
            9'h05b: {plain, shifted} = {1'b0, 4'd11, 3'd3, 1'b0, 4'd11, 3'd1}; // ] }
            9'h05d: {plain, shifted} = {1'b0, 4'd11, 3'd2, 1'b0, 4'd11, 3'd2}; // backslash
            9'h04c: {plain, shifted} = {1'b0, 4'd9, 3'd3, 1'b0, 4'd10, 3'd3}; // ; :
            9'h052: {plain, shifted} = {1'b1, 4'd6, 3'd1, 1'b1, 4'd1, 3'd1}; // ' "
            9'h041: {plain, shifted} = {1'b0, 4'd8, 3'd4, 1'b1, 4'd8, 3'd4}; // , <
            9'h049: {plain, shifted} = {1'b0, 4'd9, 3'd4, 1'b1, 4'd9, 3'd4}; // . >
            9'h04a: {plain, shifted} = {1'b0, 4'd10, 3'd4, 1'b1, 4'd10, 3'd4}; // / ?

            // keypad
            9'h070: {plain, shifted} = {2{1'b0, 4'd9, 3'd1}};
            9'h069: {plain, shifted} = {2{1'b0, 4'd0, 3'd1}};
            9'h072: {plain, shifted} = {2{1'b0, 4'd1, 3'd1}};
            9'h07a: {plain, shifted} = {2{1'b0, 4'd2, 3'd1}};
            9'h06b: {plain, shifted} = {2{1'b0, 4'd3, 3'd1}};
            9'h073: {plain, shifted} = {2{1'b0, 4'd4, 3'd1}};
            9'h074: {plain, shifted} = {2{1'b0, 4'd5, 3'd1}};
            9'h06c: {plain, shifted} = {2{1'b0, 4'd6, 3'd1}};
            9'h075: {plain, shifted} = {2{1'b0, 4'd7, 3'd1}};
            9'h07d: {plain, shifted} = {2{1'b0, 4'd8, 3'd1}};
            9'h071: {plain, shifted} = {2{1'b0, 4'd9, 3'd4}}; // .
            9'h14a: {plain, shifted} = {2{1'b0, 4'd10, 3'd4}}; // /
            9'h07c: {plain, shifted} = {2{1'b1, 4'd10, 3'd3}}; // *
            9'h07b: {plain, shifted} = {2{1'b1, 4'd9, 3'd1}}; // -
            9'h079: {plain, shifted} = {2{1'b1, 4'd9, 3'd3}}; // +
            default: begin
                {plain, shifted} = 16'd0;
                is_symbol = 1'b0;
            end
        endcase
    end

    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 16; i = i + 1)
                matrix[i] <= 5'b11111;
            {shift_l, shift_r, caps, stop, force_shift} <= 5'd0;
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
                9'h076: stop <= key_pressed; // Esc
                9'h058: caps <= caps ^ key_pressed;
                default: ;
            endcase
        end

        keys <= {1'b0, ~stop, ~(force_shift ? force_value : shift), matrix[column]};
    end

endmodule
