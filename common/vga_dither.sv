// Ordered dithering of 8 bit colours for the 4 bit VGA DAC. Goes between mist_video, with
// OUT_COLOR_DEPTH 8, and the VGA pins. The syncs are delayed as much as the colours.

module vga_dither(
    input clk,
    // output pixel enable
    input ce,
    // 0 - off, 1 - 2x2, 2 - 2x2 alternating over two frames, 3 - 4x4
    input [1:0] mode,

    input [7:0] r_in,
    input [7:0] g_in,
    input [7:0] b_in,
    input hs_in,
    input vs_in,

    output reg [3:0] r_out,
    output reg [3:0] g_out,
    output reg [3:0] b_out,
    output reg hs_out,
    output reg vs_out
);

    reg [1:0] x = 2'd0;
    reg [1:0] y = 2'd0;
    reg frame = 1'b0;
    reg old_hs = 1'b0;
    reg old_vs = 1'b0;

    // restarting at the syncs keeps the pattern still
    always @(posedge clk) begin
        old_hs <= hs_in;
        old_vs <= vs_in;

        if (~old_hs & hs_in) begin
            x <= 2'd0;
            y <= y + 2'd1;
        end else if (ce) begin
            x <= x + 2'd1;
        end

        if (~old_vs & vs_in) begin
            y <= 2'd0;
            frame <= ~frame;
        end
    end

    // Bayer thresholds: the low bits of the position choose the high bits of the threshold.
    // In mode 2 half of the 2x2 cells are in the opposite phase, to hide the flicker.
    wire [1:0] bayer = {x[0] ^ y[0], y[0]};
    wire [1:0] bayer4 = {x[1] ^ y[1], y[1]};
    wire phase = frame ^ x[1] ^ y[1];

    reg [3:0] threshold;
    always @(*) begin
        case (mode)
            2'd1: threshold = {bayer, 2'b10};
            2'd2: threshold = {bayer, phase, 1'b1};
            2'd3: threshold = {bayer, bayer4};
            default: threshold = 4'd0;
        endcase
    end

    // c is scaled to 0-240 first: white is level 15 and the sum can't overflow
    function [3:0] dither(input [7:0] c);
        reg [7:0] sum;
        begin
            sum = c - {4'd0, c[7:4]} + {4'd0, threshold};
            dither = mode == 2'd0 ? c[7:4] : sum[7:4];
        end
    endfunction

    always @(posedge clk) begin
        r_out <= dither(r_in);
        g_out <= dither(g_in);
        b_out <= dither(b_in);
        hs_out <= hs_in;
        vs_out <= vs_in;
    end

endmodule
