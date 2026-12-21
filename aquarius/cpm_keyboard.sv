//
// cpm_keyboard.sv
//
// ASCII keyboard of the CP/M cartridge, port 08: the next character, or 0 when there
// is none. US layout, with repeat and room for 15 characters. The arrows give the
// control codes of WordStar: E, X, S and D.
//

module cpm_keyboard #(
    parameter CLK_HZ = 57_272_727
) (
    input clk,
    input reset,
    input enable,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input rd,
    output [7:0] dout
);

localparam DELAY = CLK_HZ / 2;      // first repeat
localparam RATE = CLK_HZ / 20;

// {without shift, with shift}
function [15:0] ascii(input [7:0] code);
    case (code)
        8'h1C: ascii = "aA"; 8'h32: ascii = "bB"; 8'h21: ascii = "cC"; 8'h23: ascii = "dD";
        8'h24: ascii = "eE"; 8'h2B: ascii = "fF"; 8'h34: ascii = "gG"; 8'h33: ascii = "hH";
        8'h43: ascii = "iI"; 8'h3B: ascii = "jJ"; 8'h42: ascii = "kK"; 8'h4B: ascii = "lL";
        8'h3A: ascii = "mM"; 8'h31: ascii = "nN"; 8'h44: ascii = "oO"; 8'h4D: ascii = "pP";
        8'h15: ascii = "qQ"; 8'h2D: ascii = "rR"; 8'h1B: ascii = "sS"; 8'h2C: ascii = "tT";
        8'h3C: ascii = "uU"; 8'h2A: ascii = "vV"; 8'h1D: ascii = "wW"; 8'h22: ascii = "xX";
        8'h35: ascii = "yY"; 8'h1A: ascii = "zZ";
        8'h16: ascii = "1!"; 8'h1E: ascii = "2@"; 8'h26: ascii = "3#"; 8'h25: ascii = "4$";
        8'h2E: ascii = "5%"; 8'h36: ascii = "6^"; 8'h3D: ascii = "7&"; 8'h3E: ascii = "8*";
        8'h46: ascii = "9("; 8'h45: ascii = "0)"; 8'h4E: ascii = "-_"; 8'h55: ascii = "=+";
        8'h54: ascii = "[{"; 8'h5B: ascii = "]}"; 8'h4C: ascii = ";:"; 8'h41: ascii = ",<";
        8'h49: ascii = ".>"; 8'h4A: ascii = "/?"; 8'h0E: ascii = "`~"; 8'h29: ascii = "  ";
        8'h52: ascii = {8'h27, 8'h22};      // ' "
        8'h5D: ascii = {8'h5C, 8'h7C};      // \ |
        8'h61: ascii = {8'h5C, 8'h7C};      // the same, key next to the left shift
        8'h5A: ascii = {2{8'h0D}};          // Enter
        8'h66: ascii = {2{8'h08}};          // Backspace
        8'h0D: ascii = {2{8'h09}};          // Tab
        8'h76: ascii = {2{8'h1B}};          // Esc
        // Keypad
        8'h70: ascii = "00"; 8'h69: ascii = "11"; 8'h72: ascii = "22"; 8'h7A: ascii = "33";
        8'h6B: ascii = "44"; 8'h73: ascii = "55"; 8'h74: ascii = "66"; 8'h6C: ascii = "77";
        8'h75: ascii = "88"; 8'h7D: ascii = "99"; 8'h71: ascii = ".."; 8'h79: ascii = "++";
        8'h7B: ascii = "--"; 8'h7C: ascii = "**";
        default: ascii = 16'd0;
    endcase
endfunction

function [7:0] ascii_extended(input [7:0] code);
    case (code)
        8'h75: ascii_extended = 8'h05;      // up
        8'h72: ascii_extended = 8'h18;      // down
        8'h6B: ascii_extended = 8'h13;      // left
        8'h74: ascii_extended = 8'h04;      // right
        8'h71: ascii_extended = 8'h7F;      // Delete
        8'h5A: ascii_extended = 8'h0D;      // Enter of the keypad
        8'h4A: ascii_extended = "/";
        default: ascii_extended = 8'd0;
    endcase
endfunction

reg shift_l = 0, shift_r = 0;
reg ctrl_l = 0, ctrl_r = 0;
reg caps = 0;
wire shift = shift_l | shift_r;
wire ctrl = ctrl_l | ctrl_r;

wire [15:0] both = ascii(key_code);
wire letter = both[15:8] >= "a" && both[15:8] <= "z";
wire [7:0] normal = (shift ^ (caps & letter)) ? both[7:0] : both[15:8];
wire [7:0] plain = key_extended ? ascii_extended(key_code) : normal;
wire [7:0] char = (ctrl & plain[6]) ? {3'd0, plain[4:0]} : plain;

reg [7:0] queue[0:15];
reg [3:0] wr_ptr = 0;
reg [3:0] rd_ptr = 0;
reg rd_last;

reg [8:0] held;                     // key that repeats
reg [7:0] held_char;
reg [25:0] timer = 0;               // 0: none

wire empty = wr_ptr == rd_ptr;
wire full = wr_ptr + 4'd1 == rd_ptr;

assign dout = empty ? 8'd0 : queue[rd_ptr];

always @(posedge clk) begin
    if (key_strobe) begin
        if (key_code == 8'h12 & ~key_extended) shift_l <= key_pressed;
        if (key_code == 8'h59 & ~key_extended) shift_r <= key_pressed;
        if (key_code == 8'h14 & ~key_extended) ctrl_l <= key_pressed;
        if (key_code == 8'h14 & key_extended) ctrl_r <= key_pressed;
        if (key_code == 8'h58 & key_pressed) caps <= ~caps;
    end

    if (reset | ~enable) begin
        wr_ptr <= 0;
        rd_ptr <= 0;
        rd_last <= 0;
        timer <= 0;
    end else begin
        rd_last <= rd;
        if (rd_last & ~rd & ~empty) rd_ptr <= rd_ptr + 1'd1;

        if (key_strobe & key_pressed & |char) begin
            if (~full) begin
                queue[wr_ptr] <= char;
                wr_ptr <= wr_ptr + 1'd1;
            end
            held <= {key_extended, key_code};
            held_char <= char;
            timer <= DELAY[25:0];
        end else if (key_strobe & ~key_pressed & held == {key_extended, key_code}) begin
            timer <= 0;
        end else if (timer == 1) begin
            // Not while the program is late, or it would go on after the key
            if (empty) begin
                queue[wr_ptr] <= held_char;
                wr_ptr <= wr_ptr + 1'd1;
            end
            timer <= RATE[25:0];
        end else if (|timer) begin
            timer <= timer - 1'd1;
        end
    end
end

endmodule
