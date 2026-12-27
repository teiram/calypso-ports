// Key matrix of the HX-20 from a US PC keyboard. A key gives its own symbol even when the HX-20 has
// it in another key, so some of them force SHIFT to be pressed or released.
// The bits are {column, row}, ten rows for each column.

module keyboard(
    input clk,
    input reset,

    input [10:0] ps2_key, // {toggle, pressed, extended, code}
    output [79:0] matrix
);

    localparam SHIFT = 7'd59;
    localparam KEEP = 2'b00;
    localparam OFF = 2'b10;
    localparam ON = 2'b11;

    // {force shift, shift, bit}, all ones without a key
    function [8:0] key_map(input shift, input [8:0] code);
        case (code)
            9'h045: key_map = shift ? {ON, 7'd11} : {KEEP, 7'd0}; // 0 )
            9'h016: key_map = {KEEP, 7'd1}; // 1 !
            9'h01e: key_map = shift ? {OFF, 7'd20} : {KEEP, 7'd2}; // 2 @
            9'h026: key_map = {KEEP, 7'd3}; // 3 #
            9'h025: key_map = {KEEP, 7'd4}; // 4 $
            9'h02e: key_map = {KEEP, 7'd5}; // 5 %
            9'h036: key_map = shift ? {ON, 7'd20} : {KEEP, 7'd6}; // 6 ^
            9'h03d: key_map = shift ? {ON, 7'd6} : {KEEP, 7'd7}; // 7 &
            9'h03e: key_map = shift ? {ON, 7'd12} : {KEEP, 7'd10}; // 8 *
            9'h046: key_map = shift ? {ON, 7'd10} : {KEEP, 7'd11}; // 9 (
            9'h00e: key_map = {KEEP, 7'd20}; // the @ ^ key
            9'h04c: key_map = shift ? {OFF, 7'd12} : {KEEP, 7'd13}; // ; :
            9'h041: key_map = {KEEP, 7'd14}; // , <
            9'h04e: key_map = shift ? {ON, 7'd0} : {KEEP, 7'd15}; // - _
            9'h055: key_map = shift ? {ON, 7'd13} : {ON, 7'd15}; // = +
            9'h049: key_map = {KEEP, 7'd16}; // . >
            9'h04a: key_map = {KEEP, 7'd17}; // / ?
            9'h052: key_map = shift ? {ON, 7'd2} : {ON, 7'd7}; // ' "
            9'h054: key_map = {KEEP, 7'd53}; // [ {
            9'h05b: key_map = {KEEP, 7'd54}; // ] }
            9'h05d, 9'h061: key_map = {KEEP, 7'd55}; // \ |
            9'h01c: key_map = {KEEP, 7'd21}; // A
            9'h032: key_map = {KEEP, 7'd22}; // B
            9'h021: key_map = {KEEP, 7'd23}; // C
            9'h023: key_map = {KEEP, 7'd24}; // D
            9'h024: key_map = {KEEP, 7'd25}; // E
            9'h02b: key_map = {KEEP, 7'd26}; // F
            9'h034: key_map = {KEEP, 7'd27}; // G
            9'h033: key_map = {KEEP, 7'd30}; // H
            9'h043: key_map = {KEEP, 7'd31}; // I
            9'h03b: key_map = {KEEP, 7'd32}; // J
            9'h042: key_map = {KEEP, 7'd33}; // K
            9'h04b: key_map = {KEEP, 7'd34}; // L
            9'h03a: key_map = {KEEP, 7'd35}; // M
            9'h031: key_map = {KEEP, 7'd36}; // N
            9'h044: key_map = {KEEP, 7'd37}; // O
            9'h04d: key_map = {KEEP, 7'd40}; // P
            9'h015: key_map = {KEEP, 7'd41}; // Q
            9'h02d: key_map = {KEEP, 7'd42}; // R
            9'h01b: key_map = {KEEP, 7'd43}; // S
            9'h02c: key_map = {KEEP, 7'd44}; // T
            9'h03c: key_map = {KEEP, 7'd45}; // U
            9'h02a: key_map = {KEEP, 7'd46}; // V
            9'h01d: key_map = {KEEP, 7'd47}; // W
            9'h022: key_map = {KEEP, 7'd50}; // X
            9'h035: key_map = {KEEP, 7'd51}; // Y
            9'h01a: key_map = {KEEP, 7'd52}; // Z
            9'h005: key_map = {KEEP, 7'd8}; // F1: PF1
            9'h006: key_map = {KEEP, 7'd18}; // F2: PF2
            9'h004: key_map = {KEEP, 7'd28}; // F3: PF3
            9'h00c: key_map = {KEEP, 7'd38}; // F4: PF4
            9'h003: key_map = {KEEP, 7'd48}; // F5: PF5
            9'h00b: key_map = {KEEP, 7'd73}; // F6: PAUSE
            9'h083: key_map = {KEEP, 7'd75}; // F7: MENU
            9'h00a, 9'h076: key_map = {KEEP, 7'd72}; // F8, Esc: BREAK
            9'h001: key_map = {KEEP, 7'd58}; // F9: PAPER FEED
            9'h05a, 9'h15a: key_map = {KEEP, 7'd60}; // RETURN
            9'h029: key_map = {KEEP, 7'd61}; // space
            9'h00d: key_map = {KEEP, 7'd62}; // TAB
            9'h077: key_map = {KEEP, 7'd65}; // NUM
            9'h011, 9'h111: key_map = {KEEP, 7'd66}; // Alt: GRPH
            9'h058: key_map = {KEEP, 7'd67}; // CAPS LOCK
            9'h014, 9'h114: key_map = {KEEP, 7'd69}; // CTRL
            9'h16c: key_map = {KEEP, 7'd70}; // Home: HOME, CLR
            9'h17d: key_map = {KEEP, 7'd71}; // Page Up: SCRN
            9'h066, 9'h171: key_map = {OFF, 7'd74}; // Backspace, Del: DEL
            9'h170: key_map = {ON, 7'd74}; // Ins: INS
            9'h16b: key_map = {OFF, 7'd57}; // left
            9'h174: key_map = {OFF, 7'd56}; // right
            9'h175: key_map = {ON, 7'd57}; // up
            9'h172: key_map = {ON, 7'd56}; // down
            9'h070: key_map = {OFF, 7'd0}; // keypad
            9'h069: key_map = {OFF, 7'd1};
            9'h072: key_map = {OFF, 7'd2};
            9'h07a: key_map = {OFF, 7'd3};
            9'h06b: key_map = {OFF, 7'd4};
            9'h073: key_map = {OFF, 7'd5};
            9'h074: key_map = {OFF, 7'd6};
            9'h06c: key_map = {OFF, 7'd7};
            9'h075: key_map = {OFF, 7'd10};
            9'h07d: key_map = {OFF, 7'd11};
            9'h071: key_map = {OFF, 7'd16};
            9'h079: key_map = {ON, 7'd13};
            9'h07b: key_map = {OFF, 7'd15};
            9'h07c: key_map = {ON, 7'd12};
            9'h14a: key_map = {OFF, 7'd17};
            default: key_map = 9'h1ff;
        endcase
    endfunction

    reg [79:0] keys;
    reg left;
    reg right;
    reg force_shift;
    reg forced;
    reg [8:0] force_key;

    // the bit that each PC key pressed, as the shift can change before the release
    (* ramstyle = "M9K, no_rw_check" *) reg [6:0] held [0:511];
    reg [6:0] held_q;
    reg old_toggle;
    reg releasing;
    reg [1:0] step;
    reg [8:0] code;
    reg [8:0] found;

    assign matrix = {keys[79:60], force_shift ? forced : left | right, keys[58:0]};

    always @(posedge clk) begin
        held_q <= held[code];
        if (step == 2'd2 & ~releasing)
            held[code] <= found[6:0];
    end

    always @(posedge clk) begin
        old_toggle <= ps2_key[10];
        found <= key_map(left | right, code);
        if (reset) begin
            keys <= 80'd0;
            left <= 1'b0;
            right <= 1'b0;
            force_shift <= 1'b0;
            step <= 2'd0;
        end else if (step == 2'd0) begin
            if (old_toggle != ps2_key[10]) begin
                code <= ps2_key[8:0];
                releasing <= ~ps2_key[9];
                step <= 2'd1;
            end
        end else if (step == 2'd1) begin
            step <= 2'd2;
        end else begin
            step <= 2'd0;
            if (code == 9'h012) begin
                left <= ~releasing;
            end else if (code == 9'h059) begin
                right <= ~releasing;
            end else if (~&found) begin
                if (releasing) begin
                    keys[held_q] <= 1'b0;
                    if (force_key == code)
                        force_shift <= 1'b0;
                end else begin
                    keys[found[6:0]] <= 1'b1;
                    force_shift <= found[8];
                    forced <= found[7];
                    force_key <= code;
                end
            end
        end
    end

endmodule
