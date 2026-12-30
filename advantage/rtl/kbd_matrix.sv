// PS/2 set 2 -> Advantage 12 x 8 key matrix, as scanned by the 8035 firmware.
// Table from running the original aux ROM (tools/aux_emu/keymap_plain.json).
// Shift, ctrl and alt are matrix keys. The cursor
// keys are the ones of the keypad, as in the genuine keyboard. Not mapped: function, caps lock, cursor lock.

module kbd_matrix (
    input clk,
    input reset,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [3:0] col_sel,
    output [7:0] rows_n
);

    reg [7:0] m [0:11];
    reg [3:0] col;
    reg [2:0] row;
    reg ok;
    integer i;

    // {ok, col, row}
    function [7:0] key_pos(input [7:0] code);
        case (code)
            8'h0D: key_pos = {1'b1, 4'd11, 3'd2};
            8'h0E: key_pos = {1'b1, 4'd2, 3'd0};
            8'h15: key_pos = {1'b1, 4'd6, 3'd1};
            8'h16: key_pos = {1'b1, 4'd11, 3'd5};
            8'h1A: key_pos = {1'b1, 4'd4, 3'd7};
            8'h1B: key_pos = {1'b1, 4'd9, 3'd3};
            8'h1C: key_pos = {1'b1, 4'd5, 3'd2};
            8'h1D: key_pos = {1'b1, 4'd7, 3'd2};
            8'h1E: key_pos = {1'b1, 4'd6, 3'd0};
            8'h21: key_pos = {1'b1, 4'd8, 3'd3};
            8'h22: key_pos = {1'b1, 4'd10, 3'd3};
            8'h23: key_pos = {1'b1, 4'd10, 3'd1};
            8'h24: key_pos = {1'b1, 4'd5, 3'd1};
            8'h25: key_pos = {1'b1, 4'd5, 3'd0};
            8'h26: key_pos = {1'b1, 4'd7, 3'd5};
            8'h29: key_pos = {1'b1, 4'd10, 3'd7};
            8'h2A: key_pos = {1'b1, 4'd8, 3'd7};
            8'h2B: key_pos = {1'b1, 4'd8, 3'd1};
            8'h2C: key_pos = {1'b1, 4'd8, 3'd0};
            8'h2D: key_pos = {1'b1, 4'd9, 3'd1};
            8'h2E: key_pos = {1'b1, 4'd4, 3'd0};
            8'h31: key_pos = {1'b1, 4'd9, 3'd7};
            8'h32: key_pos = {1'b1, 4'd10, 3'd2};
            8'h33: key_pos = {1'b1, 4'd10, 3'd5};
            8'h34: key_pos = {1'b1, 4'd8, 3'd2};
            8'h35: key_pos = {1'b1, 4'd8, 3'd5};
            8'h36: key_pos = {1'b1, 4'd9, 3'd6};
            8'h3A: key_pos = {1'b1, 4'd4, 3'd3};
            8'h3B: key_pos = {1'b1, 4'd9, 3'd2};
            8'h3C: key_pos = {1'b1, 4'd10, 3'd0};
            8'h3D: key_pos = {1'b1, 4'd8, 3'd6};
            8'h3E: key_pos = {1'b1, 4'd10, 3'd6};
            8'h41: key_pos = {1'b1, 4'd5, 3'd7};
            8'h42: key_pos = {1'b1, 4'd4, 3'd2};
            8'h43: key_pos = {1'b1, 4'd9, 3'd5};
            8'h44: key_pos = {1'b1, 4'd4, 3'd1};
            8'h45: key_pos = {1'b1, 4'd4, 3'd5};
            8'h46: key_pos = {1'b1, 4'd9, 3'd0};
            8'h49: key_pos = {1'b1, 4'd7, 3'd7};
            8'h4A: key_pos = {1'b1, 4'd11, 3'd7};
            8'h4B: key_pos = {1'b1, 4'd5, 3'd3};
            8'h4C: key_pos = {1'b1, 4'd7, 3'd3};
            8'h4D: key_pos = {1'b1, 4'd5, 3'd5};
            8'h4E: key_pos = {1'b1, 4'd7, 3'd0};
            8'h52: key_pos = {1'b1, 4'd11, 3'd3};
            8'h54: key_pos = {1'b1, 4'd6, 3'd2};
            8'h55: key_pos = {1'b1, 4'd6, 3'd5};
            8'h5A: key_pos = {1'b1, 4'd2, 3'd2};
            8'h5B: key_pos = {1'b1, 4'd11, 3'd1};
            8'h5D: key_pos = {1'b1, 4'd3, 3'd6};
            8'h66: key_pos = {1'b1, 4'd11, 3'd0};
            8'h76: key_pos = {1'b1, 4'd3, 3'd5};
            8'h69: key_pos = {1'b1, 4'd2, 3'd3};    // keypad, 1 to 9
            8'h72: key_pos = {1'b1, 4'd3, 3'd2};
            8'h7A: key_pos = {1'b1, 4'd1, 3'd2};
            8'h6B: key_pos = {1'b1, 4'd2, 3'd1};
            8'h73: key_pos = {1'b1, 4'd3, 3'd1};
            8'h74: key_pos = {1'b1, 4'd1, 3'd1};
            8'h6C: key_pos = {1'b1, 4'd2, 3'd5};
            8'h75: key_pos = {1'b1, 4'd3, 3'd0};
            8'h7D: key_pos = {1'b1, 4'd1, 3'd6};
            8'h70: key_pos = {1'b1, 4'd3, 3'd7};    // 0
            8'h71: key_pos = {1'b1, 4'd3, 3'd3};    // .
            8'h7B: key_pos = {1'b1, 4'd2, 3'd4};    // -
            8'h12: key_pos = {1'b1, 4'd0, 3'd3};    // left shift
            8'h59: key_pos = {1'b1, 4'd0, 3'd7};    // right shift
            8'h14: key_pos = {1'b1, 4'd0, 3'd2};    // ctrl
            8'h11: key_pos = {1'b1, 4'd0, 3'd5};    // alt
            default: key_pos = 8'h00;
        endcase
    endfunction

    always @* begin
        if (!key_extended) begin
            {ok, col, row} = key_pos(key_code);
        end else begin
            case (key_code)
                8'h14: {ok, col, row} = {1'b1, 4'd0, 3'd2};    // right ctrl
                8'h11: {ok, col, row} = {1'b1, 4'd0, 3'd5};    // right alt
                8'h75: {ok, col, row} = {1'b1, 4'd3, 3'd0};    // up
                8'h72: {ok, col, row} = {1'b1, 4'd3, 3'd2};    // down
                8'h6B: {ok, col, row} = {1'b1, 4'd2, 3'd1};    // left
                8'h74: {ok, col, row} = {1'b1, 4'd1, 3'd1};    // right
                8'h5A: {ok, col, row} = {1'b1, 4'd1, 3'd3};    // keypad enter
                default: {ok, col, row} = 8'h00;
            endcase
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 12; i = i + 1) m[i] <= 8'h00;
        end else if (key_strobe && ok) begin
            m[col][row] <= key_pressed;
        end
    end

    assign rows_n = (col_sel < 4'd12) ? ~m[col_sel] : 8'hFF;

endmodule
