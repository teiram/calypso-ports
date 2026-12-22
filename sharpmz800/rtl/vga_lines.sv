// Picture for the monitor as 720x576 at 50 Hz. A line of the computer has 1136 dots of 17.75 MHz, that
// monitors sample unevenly. This stores each line and sends it two times with 864 pixels of 27 MHz,
// that is exactly the same time, or once for a television. Both clocks come from the same crystal,
// so they never lose the step.
//
// Wide: a pixel for each dot, sharp, but the picture is 28% wider than the original.
// Original: 25 pixels for each 32 dots, with the original proportions. Each pixel is the average of
// the part of the line that it covers, so all the dots have the same weight.

module vga_lines(
    input clk, // of the computer
    input ce, // dot clock
    input [10:0] h, // from the left border
    input [8:0] v,
    input [3:0] color, // of the dot before h: I, G, R, B

    input clk_pixel, // 27 MHz
    input tv, // 15 kHz
    input wide,
    input [1:0] scanlines,

    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb,
    output reg [3:0] r,
    output reg [3:0] g,
    output reg [3:0] b
);

    /////////////////  COMPUTER  /////////////////

    localparam DOTS = 11'd928;
    localparam LINE_READY = 11'd930;

    reg [7:0] mem[1024]; // two lines, with two dots in each byte
    wire [10:0] dot = h - 11'd1;
    reg [3:0] even;
    reg ready;
    reg [8:0] ready_v;

    initial ready = 1'b0;

    always @(posedge clk) begin
        if (ce) begin
            if (~dot[0])
                even <= color;
            else if (dot < DOTS)
                mem[{v[0], dot[9:1]}] <= {color, even};
            if (h == LINE_READY) begin
                ready <= ~ready;
                ready_v <= v;
            end
        end
    end

    /////////////////  RASTER OF THE MONITOR  /////////////////

    localparam LAST = 11'd1727; // two lines of 864
    localparam H_SYNC = 10'd12;
    localparam H_BACK = 10'd76;
    localparam H_PICTURE = 10'd144;

    reg [2:0] sync;
    reg [10:0] pos;
    reg [8:0] line;
    wire start = sync[2] ^ sync[1];
    wire second = pos >= 11'd864;
    wire [9:0] x = tv ? pos[10:1] : second ? pos - 11'd864 : pos[9:0];
    wire next = ~tv | pos[0];

    initial begin
        sync = 3'd0;
        pos = 11'd0;
        line = 9'd0;
    end

    always @(posedge clk_pixel) begin
        sync <= {sync[1:0], ready};
        // it only moves the first time: the synchronizer can be a pixel late
        pos <= pos == LAST | (start & pos > 11'd2 & pos < LAST - 11'd1) ? 11'd0 : pos + 11'd1;
        if (pos == 11'd8)
            line <= ready_v;
    end

    /////////////////  DOTS  /////////////////

    // Position in the line, in dots and 1/25 of a dot. A pixel has 32/25 of a dot, or one if it is wide.
    // It starts 8 pixels before the picture, to have the first dots ready.
    reg [9:0] at;
    reg [4:0] part;
    wire [5:0] part_next = {1'b0, part} + 6'd7;

    // the byte of the dot and the next one
    reg [7:0] byte_1;
    reg [7:0] byte_old;
    reg [7:0] byte_kept;
    reg at_moved;
    wire [7:0] byte_0 = at_moved ? byte_old : byte_kept;
    wire [8:0] fetch = at[9:1] + 9'd1;
    reg [8:0] old_at;
    reg odd_1;
    reg [4:0] part_1;

    // the part of each of the three dots in the pixel, in 1/32
    wire [15:0] bytes = {byte_1, byte_0};
    wire [3:0] dot_a = odd_1 ? bytes[7:4] : bytes[3:0];
    wire [3:0] dot_b = odd_1 ? bytes[11:8] : bytes[7:4];
    wire [3:0] dot_c = odd_1 ? bytes[15:12] : bytes[11:8];
    wire [5:0] part_a = wide ? 6'd32 : 6'd25 - {1'b0, part_1};
    wire [5:0] part_bc = 6'd32 - part_a;
    wire [5:0] part_b = part_bc > 6'd25 ? 6'd25 : part_bc;
    wire [5:0] part_c = part_bc - part_b;

    reg [6:0] sum_r;
    reg [6:0] sum_g;
    reg [6:0] sum_b;
    reg [1:0] hs_d;
    reg [1:0] hb_d;
    reg [1:0] vs_d;
    reg [1:0] vb_d;
    reg [1:0] dark_1;
    reg [1:0] dark_2;

    always @(posedge clk_pixel) begin
        if (next) begin
            if (x == H_PICTURE - 10'd9) begin
                at <= wide ? 10'd106 : 10'd2;
                part <= wide ? 5'd0 : 5'd24;
            end else if (wide) begin
                at <= at + 10'd1;
            end else if (part_next >= 6'd25) begin
                at <= at + 10'd2;
                part <= part_next - 6'd25;
            end else begin
                at <= at + 10'd1;
                part <= part_next[4:0];
            end

            // first step: the memory
            byte_1 <= mem[{line[0], fetch}];
            byte_old <= byte_1;
            byte_kept <= byte_0;
            old_at <= at[9:1];
            at_moved <= at[9:1] != old_at;
            odd_1 <= at[0];
            part_1 <= part;
            hs_d[0] <= ~(x >= H_SYNC & x < H_BACK);
            vs_d[0] <= ~(line >= 9'd290 & line < 9'd293);
            hb_d[0] <= x < H_PICTURE;
            vb_d[0] <= line >= 9'd288;
            dark_1 <= second & ~tv ? scanlines : 2'd0;

            // second step: the average
            sum_r <= part_a*level(dot_a[1], dot_a) + part_b*level(dot_b[1], dot_b) + part_c*level(dot_c[1], dot_c);
            sum_g <= part_a*level(dot_a[2], dot_a) + part_b*level(dot_b[2], dot_b) + part_c*level(dot_c[2], dot_c);
            sum_b <= part_a*level(dot_a[0], dot_a) + part_b*level(dot_b[0], dot_b) + part_c*level(dot_c[0], dot_c);
            {hs_d[1], vs_d[1], hb_d[1], vb_d[1]} <= {hs_d[0], vs_d[0], hb_d[0], vb_d[0]};
            dark_2 <= dark_1;

            // third step: the levels
            {hs, vs, hb, vb} <= {hs_d[1], vs_d[1], hb_d[1], vb_d[1]};
            r <= hb_d[1] | vb_d[1] ? 4'd0 : darker(sum_r, dark_2);
            g <= hb_d[1] | vb_d[1] ? 4'd0 : darker(sum_g, dark_2);
            b <= hb_d[1] | vb_d[1] ? 4'd0 : darker(sum_b, dark_2);
        end
    end

    // 0 off, 1 dark gray of the color 8, 2 normal, 3 bright
    function [1:0] level(input on, input [3:0] c);
        level = on ? {1'b1, c[3]} : {1'b0, c == 4'd8};
    endfunction

    // from 0-96 to 0-15
    function [3:0] darker(input [6:0] sum, input [1:0] less);
        reg [9:0] full;
        begin
            full = {3'd0, sum}*10'd5;
            case (less)
                2'd0: ;
                2'd1: full = full - (full >> 2);
                2'd2: full = full >> 1;
                default: full = full >> 2;
            endcase
            full = full + 10'd16;
            darker = full[8:5];
        end
    endfunction

endmodule
