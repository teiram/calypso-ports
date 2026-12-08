// PS/2 set 2 -> alphatronic P2 16 x 8 key matrix, as the 8041 scans it.
// Positions as MAME (alphatpx.cpp, alphatp2): a PC keyboard with the German layout,
// so Z and Y swap, - is ß, = is ´, [ ; ' are Ü Ö Ä, ] is + *, \ is # ^, / is - _.
// Backspace is also cursor left (the MOS uses it as backspace), right Ctrl is the
// Korrektur key (C), left Ctrl is Repeat (®), Num Lock is SM (typewriter mode).

module kbd_matrix (
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [3:0] col_sel,
    input [2:0] row_sel,
    output key_down
);

    reg [7:0] m [0:15];
    reg [3:0] col;
    reg [2:0] row;
    reg ok;
    integer i;

    // {ok, col, row}
    function [7:0] key_pos(input [7:0] code);
        case (code)
            8'h1D: key_pos = {1'b1, 4'd0, 3'd0};    // W
            8'h1B: key_pos = {1'b1, 4'd0, 3'd1};    // S
            8'h22: key_pos = {1'b1, 4'd0, 3'd2};    // X
            8'h66: key_pos = {1'b1, 4'd0, 3'd3};    // backspace = cursor left
            8'h15: key_pos = {1'b1, 4'd0, 3'd4};    // Q
            8'h16: key_pos = {1'b1, 4'd0, 3'd7};    // 1
            8'h24: key_pos = {1'b1, 4'd1, 3'd0};    // E
            8'h23: key_pos = {1'b1, 4'd1, 3'd1};    // D
            8'h21: key_pos = {1'b1, 4'd1, 3'd2};    // C
            8'h29: key_pos = {1'b1, 4'd1, 3'd3};    // space
            8'h03: key_pos = {1'b1, 4'd1, 3'd4};    // F5
            8'h1E: key_pos = {1'b1, 4'd1, 3'd7};    // 2
            8'h2D: key_pos = {1'b1, 4'd2, 3'd0};    // R
            8'h2B: key_pos = {1'b1, 4'd2, 3'd1};    // F
            8'h2A: key_pos = {1'b1, 4'd2, 3'd2};    // V
            8'h0B: key_pos = {1'b1, 4'd2, 3'd4};    // F6
            8'h26: key_pos = {1'b1, 4'd2, 3'd7};    // 3
            8'h2C: key_pos = {1'b1, 4'd3, 3'd0};    // T
            8'h34: key_pos = {1'b1, 4'd3, 3'd1};    // G
            8'h32: key_pos = {1'b1, 4'd3, 3'd2};    // B
            8'h1C: key_pos = {1'b1, 4'd3, 3'd4};    // A
            8'h25: key_pos = {1'b1, 4'd3, 3'd7};    // 4
            8'h35: key_pos = {1'b1, 4'd4, 3'd0};    // Z (PC Y)
            8'h33: key_pos = {1'b1, 4'd4, 3'd1};    // H
            8'h31: key_pos = {1'b1, 4'd4, 3'd2};    // N
            8'h58: key_pos = {1'b1, 4'd4, 3'd4};    // shift lock
            8'h2E: key_pos = {1'b1, 4'd4, 3'd7};    // 5
            8'h3C: key_pos = {1'b1, 4'd5, 3'd0};    // U
            8'h3B: key_pos = {1'b1, 4'd5, 3'd1};    // J
            8'h3A: key_pos = {1'b1, 4'd5, 3'd2};    // M
            8'h1A: key_pos = {1'b1, 4'd5, 3'd4};    // Y (PC Z)
            8'h36: key_pos = {1'b1, 4'd5, 3'd7};    // 6
            8'h43: key_pos = {1'b1, 4'd6, 3'd0};    // I
            8'h42: key_pos = {1'b1, 4'd6, 3'd1};    // K
            8'h41: key_pos = {1'b1, 4'd6, 3'd2};    // , ;
            8'h61: key_pos = {1'b1, 4'd6, 3'd4};    // < >
            8'h3D: key_pos = {1'b1, 4'd6, 3'd7};    // 7
            8'h44: key_pos = {1'b1, 4'd7, 3'd0};    // O
            8'h4B: key_pos = {1'b1, 4'd7, 3'd1};    // L
            8'h49: key_pos = {1'b1, 4'd7, 3'd2};    // . :
            8'h12: key_pos = {1'b1, 4'd7, 3'd4};    // left shift
            8'h3E: key_pos = {1'b1, 4'd7, 3'd7};    // 8
            8'h4D: key_pos = {1'b1, 4'd8, 3'd0};    // P
            8'h4C: key_pos = {1'b1, 4'd8, 3'd1};    // Ö
            8'h4A: key_pos = {1'b1, 4'd8, 3'd2};    // - _
            8'h46: key_pos = {1'b1, 4'd8, 3'd7};    // 9
            8'h54: key_pos = {1'b1, 4'd9, 3'd0};    // Ü
            8'h52: key_pos = {1'b1, 4'd9, 3'd1};    // Ä
            8'h59: key_pos = {1'b1, 4'd9, 3'd2};    // right shift
            8'h70: key_pos = {1'b1, 4'd9, 3'd3};    // pad 0
            8'h45: key_pos = {1'b1, 4'd9, 3'd7};    // 0
            8'h5B: key_pos = {1'b1, 4'd10, 3'd0};   // + *
            8'h5D: key_pos = {1'b1, 4'd10, 3'd1};   // # ^
            8'h76: key_pos = {1'b1, 4'd10, 3'd2};   // ESC
            8'h71: key_pos = {1'b1, 4'd10, 3'd3};   // pad .
            8'h4E: key_pos = {1'b1, 4'd10, 3'd7};   // ß ?
            8'h0D: key_pos = {1'b1, 4'd11, 3'd0};   // TAB
            8'h5A: key_pos = {1'b1, 4'd11, 3'd1};   // enter
            8'h69: key_pos = {1'b1, 4'd11, 3'd2};   // pad 1
            8'h79: key_pos = {1'b1, 4'd11, 3'd3};   // pad +
            8'h55: key_pos = {1'b1, 4'd11, 3'd7};   // ´ `
            8'h6C: key_pos = {1'b1, 4'd12, 3'd0};   // pad 7
            8'h6B: key_pos = {1'b1, 4'd12, 3'd1};   // pad 4
            8'h72: key_pos = {1'b1, 4'd12, 3'd2};   // pad 2
            8'h0C: key_pos = {1'b1, 4'd12, 3'd7};   // F4
            8'h7C: key_pos = {1'b1, 4'd13, 3'd1};   // pad *
            8'h14: key_pos = {1'b1, 4'd13, 3'd2};   // left ctrl = repeat
            8'h04: key_pos = {1'b1, 4'd13, 3'd7};   // F3
            8'h7D: key_pos = {1'b1, 4'd14, 3'd0};   // pad 9
            8'h74: key_pos = {1'b1, 4'd14, 3'd1};   // pad 6
            8'h7B: key_pos = {1'b1, 4'd14, 3'd2};   // pad -
            8'h06: key_pos = {1'b1, 4'd14, 3'd7};   // F2
            8'h75: key_pos = {1'b1, 4'd15, 3'd0};   // pad 8
            8'h73: key_pos = {1'b1, 4'd15, 3'd1};   // pad 5
            8'h7A: key_pos = {1'b1, 4'd15, 3'd2};   // pad 3
            8'h05: key_pos = {1'b1, 4'd15, 3'd4};   // F1
            8'h77: key_pos = {1'b1, 4'd15, 3'd7};   // num lock = SM
            default: key_pos = 8'h00;
        endcase
    endfunction

    always @* begin
        if (!key_extended) begin
            {ok, col, row} = key_pos(key_code);
        end else begin
            case (key_code)
                8'h6B: {ok, col, row} = {1'b1, 4'd0, 3'd3};    // cursor left
                8'h74: {ok, col, row} = {1'b1, 4'd2, 3'd3};    // cursor right
                8'h72: {ok, col, row} = {1'b1, 4'd3, 3'd3};    // cursor down
                8'h75: {ok, col, row} = {1'b1, 4'd5, 3'd3};    // cursor up
                8'h6C: {ok, col, row} = {1'b1, 4'd7, 3'd3};    // home
                8'h14: {ok, col, row} = {1'b1, 4'd8, 3'd3};    // right ctrl = Korrektur
                8'h5A: {ok, col, row} = {1'b1, 4'd8, 3'd4};    // pad enter
                8'h4A: {ok, col, row} = {1'b1, 4'd13, 3'd0};   // pad /
                default: {ok, col, row} = 8'h00;
            endcase
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 16; i = i + 1) m[i] <= 8'h00;
        end else if (key_strobe && ok) begin
            m[col][row] <= key_pressed;
        end
    end

    assign key_down = m[col_sel][row_sel];

endmodule
