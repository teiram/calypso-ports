// PS/2 keyboard to the 61 keys of the Alto, that the programs read as four
// words. Each key has its word and its bit, from the least significant one.

module alto_keyboard(
    input clk,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    // 1 = pressed
    output reg [63:0] keys,
    output reg alt
);

    reg [5:0] key;
    reg valid;

    always @(*) begin
        valid = 1'b1;
        key = 6'd0;
        case ({key_extended, key_code})
            9'h02E: key = {2'd0, 4'd15}; // 5
            9'h025: key = {2'd0, 4'd14}; // 4
            9'h036: key = {2'd0, 4'd13}; // 6
            9'h024: key = {2'd0, 4'd12}; // E
            9'h03D: key = {2'd0, 4'd11}; // 7
            9'h023: key = {2'd0, 4'd10}; // D
            9'h03C: key = {2'd0, 4'd9};  // U
            9'h02A: key = {2'd0, 4'd8};  // V
            9'h045: key = {2'd0, 4'd7};  // 0
            9'h042: key = {2'd0, 4'd6};  // K
            9'h04E: key = {2'd0, 4'd5};  // -
            9'h04D: key = {2'd0, 4'd4};  // P
            9'h04A: key = {2'd0, 4'd3};  // /
            9'h05D: key = {2'd0, 4'd2};  // \
            9'h009: key = {2'd0, 4'd1};  // LF: F10
            9'h066: key = {2'd0, 4'd0};  // BS

            9'h026: key = {2'd1, 4'd15}; // 3
            9'h01E: key = {2'd1, 4'd14}; // 2
            9'h01D: key = {2'd1, 4'd13}; // W
            9'h015: key = {2'd1, 4'd12}; // Q
            9'h01B: key = {2'd1, 4'd11}; // S
            9'h01C: key = {2'd1, 4'd10}; // A
            9'h046: key = {2'd1, 4'd9};  // 9
            9'h043: key = {2'd1, 4'd8};  // I
            9'h022: key = {2'd1, 4'd7};  // X
            9'h044: key = {2'd1, 4'd6};  // O
            9'h04B: key = {2'd1, 4'd5};  // L
            9'h041: key = {2'd1, 4'd4};  // ,
            9'h052: key = {2'd1, 4'd3};  // '
            9'h05B: key = {2'd1, 4'd2};  // ]
            9'h00A: key = {2'd1, 4'd1};  // Blank, middle: F8
            9'h083: key = {2'd1, 4'd0};  // Blank, top: F7

            9'h016: key = {2'd2, 4'd15}; // 1
            9'h076: key = {2'd2, 4'd14}; // ESC
            9'h00D: key = {2'd2, 4'd13}; // TAB
            9'h02B: key = {2'd2, 4'd12}; // F
            9'h014: key = {2'd2, 4'd11}; // CTRL
            9'h114: key = {2'd2, 4'd11}; // CTRL, right
            9'h021: key = {2'd2, 4'd10}; // C
            9'h03B: key = {2'd2, 4'd9};  // J
            9'h032: key = {2'd2, 4'd8};  // B
            9'h01A: key = {2'd2, 4'd7};  // Z
            9'h012: key = {2'd2, 4'd6};  // SHIFT, left
            9'h049: key = {2'd2, 4'd5};  // .
            9'h04C: key = {2'd2, 4'd4};  // ;
            9'h05A: key = {2'd2, 4'd3};  // RETURN
            9'h15A: key = {2'd2, 4'd3};  // RETURN of the keypad
            9'h00E: key = {2'd2, 4'd2};  // Left arrow: `
            9'h16B: key = {2'd2, 4'd2};  // Left arrow
            9'h171: key = {2'd2, 4'd1};  // DEL

            9'h02D: key = {2'd3, 4'd15}; // R
            9'h02C: key = {2'd3, 4'd14}; // T
            9'h034: key = {2'd3, 4'd13}; // G
            9'h035: key = {2'd3, 4'd12}; // Y
            9'h033: key = {2'd3, 4'd11}; // H
            9'h03E: key = {2'd3, 4'd10}; // 8
            9'h031: key = {2'd3, 4'd9};  // N
            9'h03A: key = {2'd3, 4'd8};  // M
            9'h058: key = {2'd3, 4'd7};  // LOCK
            9'h029: key = {2'd3, 4'd6};  // SPACE
            9'h054: key = {2'd3, 4'd5};  // [
            9'h055: key = {2'd3, 4'd4};  // =
            9'h059: key = {2'd3, 4'd3};  // SHIFT, right
            9'h001: key = {2'd3, 4'd2};  // Blank, bottom: F9
            default: valid = 1'b0;
        endcase
    end

    initial begin
        keys = 64'd0;
        alt = 1'b0;
    end

    always @(posedge clk) begin
        if (key_strobe) begin
            if (valid) keys[key] <= key_pressed;
            if (key_code == 8'h11) alt <= key_pressed;
        end
    end

endmodule
