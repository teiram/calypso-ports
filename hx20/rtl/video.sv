// The LCD in the middle of a 640x480 picture, and the counter of the tape below it. With the external
// display, the LCD is at the top at half the size, with the counter at its right.
// Each dot of 25 MHz has two halves, that draw the gaps between the dots of the LCD.

module video(
    input clk, // 50 MHz

    // dot of the LCD, the answer takes three clocks
    output [6:0] lcd_x,
    output [5:0] lcd_y,
    input lcd_on,

    // external display, that draws with the same counters
    input ext_on,
    output reg ce,
    output reg [9:0] hcnt,
    output reg [9:0] vcnt,
    input ext_area,
    input ext_dot,
    input ext_colour,
    input [2:0] ext_code,
    input [1:0] ext_gap0,
    input [1:0] ext_gap1,

    input tape_show,
    input tape_micro,
    input tape_motor,
    input tape_recording,
    input [15:0] tape_position,
    input [15:0] tape_length,

    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb,
    output reg [7:0] r,
    output reg [7:0] g,
    output reg [7:0] b
);

    // the counter has 14 characters of 12x14 dots
    wire [9:0] lcd_left = ext_on ? 10'd200 : 10'd80;
    wire [9:0] lcd_top = ext_on ? 10'd8 : 10'd176;
    wire [9:0] text_left = ext_on ? 10'd460 : 10'd236;
    wire [9:0] text_top = ext_on ? 10'd32 : 10'd336;

    initial begin
        ce = 1'b0;
        hcnt = 10'd0;
        vcnt = 10'd0;
    end

    always @(posedge clk) begin
        ce <= ~ce;
        if (ce) begin
            hcnt <= hcnt + 10'd1;
            if (hcnt == 10'd799) begin
                hcnt <= 10'd0;
                vcnt <= vcnt == 10'd524 ? 10'd0 : vcnt + 10'd1;
            end
        end
    end

    wire lcd_area;
    wire lcd_dot;
    wire [1:0] gap0;
    wire [1:0] gap1;
    wire [23:0] lcd_rgb;

    hx20_lcd_video hx20_lcd_video(
        .clk(clk),
        .ce_pix(ce),
        .hcnt(hcnt),
        .vcnt(vcnt),
        .half_size(ext_on),
        .x0(lcd_left),
        .y0(lcd_top),
        .dot_area(),
        .dot_x(lcd_x),
        .dot_y(lcd_y),
        .dot_on(lcd_on),
        .area(lcd_area),
        .on(lcd_dot),
        .gap0(gap0),
        .gap1(gap1)
    );

    hx20_lcd_colour hx20_lcd_colour(
        .on(ext_area ? ext_dot : lcd_dot),
        .gap(ext_area ? (ce ? ext_gap1 : ext_gap0) : (ce ? gap1 : gap0)),
        .rgb(lcd_rgb)
    );

    // colours of the MC6847, the video chip of the display
    function [23:0] colour(input [2:0] code);
        case (code)
            3'd0: colour = 24'h07ff00; // green
            3'd1: colour = 24'hffff00; // yellow
            3'd2: colour = 24'h3b08ff; // blue
            3'd3: colour = 24'hcc003b; // red
            3'd4: colour = 24'hffffff; // white
            3'd5: colour = 24'h07e399; // cyan
            3'd6: colour = 24'hff1cff; // magenta
            3'd7: colour = 24'hff8100; // orange
        endcase
    endfunction

    // "C1 MM:SS/MM:SS"
    function [34:0] glyph(input [3:0] char);
        case (char)
            4'h0: glyph = 35'b01110_10001_10011_10101_11001_10001_01110;
            4'h1: glyph = 35'b00100_01100_00100_00100_00100_00100_01110;
            4'h2: glyph = 35'b01110_10001_00001_00010_00100_01000_11111;
            4'h3: glyph = 35'b11110_00001_00001_01110_00001_00001_11110;
            4'h4: glyph = 35'b00010_00110_01010_10010_11111_00010_00010;
            4'h5: glyph = 35'b11111_10000_10000_11110_00001_00001_11110;
            4'h6: glyph = 35'b01110_10000_10000_11110_10001_10001_01110;
            4'h7: glyph = 35'b11111_00001_00010_00100_01000_01000_01000;
            4'h8: glyph = 35'b01110_10001_10001_01110_10001_10001_01110;
            4'h9: glyph = 35'b01110_10001_10001_01111_00001_00001_01110;
            4'ha: glyph = 35'b01111_10000_10000_10000_10000_10000_01111; // C
            4'hb: glyph = 35'b00000_00100_00000_00000_00000_00100_00000; // :
            4'hc: glyph = 35'b00001_00010_00010_00100_01000_01000_10000; // /
            default: glyph = 35'd0;
        endcase
    endfunction

    wire [55:0] text = {4'ha, 3'd0, ~tape_micro, 4'hf, tape_position[15:8], 4'hb, tape_position[7:0], 4'hc,
        tape_length[15:8], 4'hb, tape_length[7:0]};
    reg [55:0] line;
    reg [3:0] left; // characters left in the line
    reg [2:0] column;
    reg half;
    reg [34:0] shape;
    reg text_dot;
    wire [9:0] text_y = vcnt - text_top;
    wire text_line = vcnt >= text_top & vcnt < text_top + 10'd14;

    always @(posedge clk) begin
        if (ce) begin
            text_dot <= left != 4'd0 & column < 3'd5 & shape[6'd34 - {3'd0, column} - {3'd0, text_y[3:1]} * 6'd5];
            if (hcnt == text_left) begin
                line <= text;
                left <= tape_show & text_line ? 4'd14 : 4'd0;
                column <= 3'd0;
                half <= 1'b0;
            end else if (left != 4'd0) begin
                half <= ~half;
                if (half) begin
                    column <= column + 3'd1;
                    if (column == 3'd5) begin
                        column <= 3'd0;
                        left <= left - 4'd1;
                        line <= {line[51:0], 4'hf};
                    end
                end
            end
        end
        shape <= glyph(line[55:52]);
    end

    // the dot of the LCD arrives two steps late, the same for all the signals
    reg [1:0] hs_d;
    reg [1:0] vs_d;
    reg [1:0] hb_d;
    reg [1:0] vb_d;

    always @(posedge clk) begin
        if (ce) begin
            hs_d <= {hs_d[0], ~(hcnt >= 10'd656 & hcnt < 10'd752)};
            vs_d <= {vs_d[0], ~(vcnt >= 10'd490 & vcnt < 10'd492)};
            hb_d <= {hb_d[0], hcnt >= 10'd640};
            vb_d <= {vb_d[0], vcnt >= 10'd480};
        end
        hs <= hs_d[1];
        vs <= vs_d[1];
        hb <= hb_d[1];
        vb <= vb_d[1];
        if (hb_d[1] | vb_d[1])
            {r, g, b} <= 24'd0;
        else if (ext_area & ext_colour)
            {r, g, b} <= colour(ext_code);
        else if (lcd_area | ext_area)
            {r, g, b} <= lcd_rgb;
        else if (text_dot)
            {r, g, b} <= tape_recording ? 24'he02020 : tape_motor ? 24'h20e040 : 24'h8a8a85;
        else
            {r, g, b} <= 24'd0;
    end

endmodule
