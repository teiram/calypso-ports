// Picture for the monitor as 640x480. A line of the computer has 1024 dots of 16 MHz, that monitors
// sample unevenly. This stores each line and sends it two times with 800 pixels of 25 MHz, that is
// exactly the same time, or once for a television. Both clocks come from the same crystal, so they
// never lose the step. It also makes the colors of the monitor.

module vga_lines(
    input clk, // of the computer
    input ce, // dot clock
    input hblank,
    input vblank,
    input [2:0] color, // green, red, blue

    input clk_pixel, // 25 MHz
    input tv, // 15 kHz
    input [23:0] mono, // for the color 1, or 0 with the color monitor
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

    reg [2:0] mem[2048]; // two lines
    reg [9:0] x_in;
    reg [8:0] v;
    reg old_hblank;
    reg old_vblank;
    reg ready;
    reg [8:0] ready_v;

    initial ready = 1'b0;

    wire [8:0] v_next = old_vblank & ~vblank ? 9'd0 : v + {8'd0, ~&v};

    // the line changes at the end of the dots, when the next one can only come after the border
    always @(posedge clk) begin
        if (ce) begin
            old_hblank <= hblank;
            if (hblank) begin
                x_in <= 10'd0;
                if (~old_hblank) begin
                    ready <= ~ready;
                    ready_v <= v;
                    old_vblank <= vblank;
                end
            end else begin
                if (old_hblank)
                    v <= v_next;
                x_in <= x_in + {9'd0, ~&x_in};
            end
        end
    end

    // the number of the line changes with its first dot
    wire [8:0] v_now = old_hblank ? v_next : v;

    always @(posedge clk) begin
        if (ce & ~hblank)
            mem[{v_now[0], x_in}] <= color;
    end

    /////////////////  RASTER OF THE MONITOR  /////////////////

    localparam LAST = 11'd1599; // two lines of 800
    localparam H_SYNC = 10'd96;
    localparam H_PICTURE = 10'd144;
    localparam H_END = 10'd784;
    localparam LINES = 9'd200;
    localparam V_SYNC = 9'd225;

    reg [2:0] sync;
    reg [10:0] pos;
    reg [8:0] line;
    wire start = sync[2] ^ sync[1];
    wire second = pos >= 11'd800;
    wire [9:0] x = tv ? pos[10:1] : second ? pos - 11'd800 : pos[9:0];
    wire [9:0] dot = x - H_PICTURE;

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

    /////////////////  COLORS  /////////////////

    reg [2:0] c;
    reg hs_1;
    reg vs_1;
    reg hb_1;
    reg vb_1;
    reg [1:0] dark_1;
    reg [11:0] rgb;

    always @(*) begin
        if (|mono)
            rgb = c[0] ? {mono[23:20], mono[15:12], mono[7:4]} : 12'd0;
        else
            rgb = {{4{c[1]}}, {4{c[2]}}, {4{c[0]}}};
    end

    always @(posedge clk_pixel) begin
        c <= mem[{line[0], dot}];
        hs_1 <= x >= H_SYNC;
        vs_1 <= line != V_SYNC;
        hb_1 <= x < H_PICTURE | x >= H_END;
        vb_1 <= line >= LINES;
        dark_1 <= second & ~tv ? scanlines : 2'd0;

        {hs, vs, hb, vb} <= {hs_1, vs_1, hb_1, vb_1};
        r <= hb_1 | vb_1 ? 4'd0 : darker(rgb[11:8], dark_1);
        g <= hb_1 | vb_1 ? 4'd0 : darker(rgb[7:4], dark_1);
        b <= hb_1 | vb_1 ? 4'd0 : darker(rgb[3:0], dark_1);
    end

    function [3:0] darker(input [3:0] level, input [1:0] less);
        case (less)
            2'd0: darker = level;
            2'd1: darker = level - {2'b00, level[3:2]};
            2'd2: darker = {1'b0, level[3:1]};
            default: darker = {2'b00, level[3:2]};
        endcase
    endfunction

endmodule
