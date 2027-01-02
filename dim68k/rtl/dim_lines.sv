// The lines of 15.98 kHz for a VGA monitor, two times each one or, with the interlaced modes, it and the other one
// that came with it. It takes the place of dim_double.sv of the original core.
//
// A line of the computer has 896 dots, 640 of them with picture. Monitors take the signal as 640x480 and sample 800
// pixels in each line, so some dots were narrower than others. Here each line has 800 pixels, of a clock that is
// 25/28 of the one of the computer, of the same crystal: they take exactly the same time, and a dot is a pixel.
//
// The modes of 100 columns have 700 dots, that do not fit in those 640 pixels. With "wide" the clock has to be the one
// of the computer: the line has its 896 dots, and the monitor shows 716 of them.

module dim_lines(
    input clk, // 28.615 MHz, twice the dots
    input pix, // changes with each dot
    input hs, // low
    input vs, // low
    input hb,
    input vb,
    input [4:0] a, // the two lines
    input [4:0] b,

    output reg wide, // the lines have more than 640 dots

    input clk_pixel, // 25.549 MHz, or 28.615 with "wide"
    output reg out_hs, // low
    output reg out_vs, // low
    output reg out_hb,
    output reg out_vb,
    output reg second,
    output reg [4:0] out
);

    /////////////////  COMPUTER  /////////////////

    (* ramstyle = "no_rw_check, M9K" *) reg [9:0] mem[2048]; // two lines

    reg old_pix;
    reg old_hs;
    reg old_hb;
    reg bank;
    reg [9:0] x; // place from the start of the sync
    reg [9:0] from; // place of the picture
    reg [9:0] to;
    reg [9:0] line_from; // the same, of the line that is complete
    reg [9:0] line_width;
    reg line_vs;
    reg line_vb;
    wire dot = pix != old_pix;
    wire start = dot & old_hs & ~hs;
    wire [9:0] place = start ? 10'd0 : x;

    always @(posedge clk) begin
        old_pix <= pix;
        if (dot) begin
            old_hs <= hs;
            old_hb <= hb;
            x <= &place ? place : place + 10'd1;
            if (old_hb & ~hb)
                from <= place;
            if (~old_hb & hb)
                to <= place;
            if (start) begin
                bank <= ~bank;
                line_from <= from;
                line_width <= to - from;
                {line_vs, line_vb} <= {vs, vb};
            end
        end
    end

    always @(posedge clk)
        if (dot)
            mem[{start ? ~bank : bank, place}] <= {b, a};

    // 64 lines with the other width: not the ones of a mode that is being programmed
    reg [5:0] other;
    wire over = line_width > 10'd640;

    always @(posedge clk)
        if (dot & start) begin
            other <= over == wide ? 6'd0 : other + 6'd1;
            if (over != wide & (&other))
                wide <= over;
        end

    /////////////////  RASTER OF THE MONITOR  /////////////////

    // the same times with both clocks
    reg big; // 896 pixels
    wire [9:0] h_sync = 10'd12;
    wire [9:0] h_back = big ? 10'd120 : 10'd108;
    wire [9:0] h_picture = big ? 10'd173 : 10'd156;
    wire [9:0] max_width = big ? 10'd716 : 10'd640;

    reg [2:0] sync;
    reg [10:0] count; // clocks from the last line of the computer
    reg [10:0] total; // clocks in one: 1600, two lines of 800, or 1792
    reg [10:0] pos;
    wire go = sync[2] ^ sync[1];
    wire [10:0] half = {1'b0, total[10:1]};

    // the synchronizer can be a clock late, so a difference of one is nothing
    always @(posedge clk_pixel) begin
        sync <= {sync[1:0], bank};
        count <= go ? 11'd1 : &count ? count : count + 11'd1;
        if (go & (count > total + 11'd1 | count + 11'd1 < total))
            total <= count;
        big <= total > 11'd1700;
        pos <= pos + 11'd1 >= total | (go & pos > 11'd2 & pos + 11'd3 < total) ? 11'd0 : pos + 11'd1;
    end

    // the line that is shown
    reg show;
    reg [9:0] show_from;
    reg [9:0] show_width;
    reg [9:0] left; // where it starts, in the middle of the visible pixels
    reg vs_1;
    reg vb_1;

    always @(posedge clk_pixel) begin
        if (pos == 11'd8) begin
            show <= ~sync[2];
            show_from <= line_from;
            show_width <= line_width;
            {vs_1, vb_1} <= {line_vs, line_vb};
        end
        left <= show_width >= max_width ? h_picture : h_picture + ((max_width - show_width) >> 1);
    end

    /////////////////  DOTS  /////////////////

    reg [9:0] h;
    reg second_1;
    wire [9:0] h_dot = h - left;
    reg [9:0] addr;
    reg hs_2;
    reg hb_2;
    reg second_2;
    reg [9:0] q;
    reg second_3;

    always @(posedge clk_pixel) begin
        h <= pos >= half ? pos - half : pos;
        second_1 <= pos >= half;

        addr <= show_from + h_dot;
        hs_2 <= ~(h >= h_sync & h < h_back);
        hb_2 <= h < left | h_dot >= show_width;
        second_2 <= second_1;

        q <= mem[{show, addr}];
        {out_hs, out_hb, second_3} <= {hs_2, hb_2, second_2};
    end

    always @(*) begin
        second = second_3;
        out = second_3 ? q[9:5] : q[4:0];
    end

    /////////////////  VERTICAL SYNC  /////////////////

    // 480 lines of picture, that start 35 lines after the sync
    reg [9:0] lines; // from the first one of the picture
    reg [9:0] total_v;
    reg [9:0] shown;
    reg [9:0] seen;
    reg old_vb;
    reg old_vs;
    reg [9:0] above;
    reg [9:0] vs_place;
    reg [1:0] vs_left;
    wire tick = out_hs & ~hs_2; // with the horizontal sync

    always @(posedge clk_pixel) begin
        above <= shown >= 10'd480 ? 10'd35 : 10'd35 + ((10'd480 - shown) >> 1);
        vs_place <= total_v < shown + above + 10'd2 ? shown + 10'd2 : total_v - above;

        if (tick) begin
            out_vb <= vb_1;
            old_vb <= vb_1;
            old_vs <= vs_1;
            if (~&lines)
                lines <= lines + 10'd1;
            if (~vb_1)
                seen <= seen + 10'd1;
            if (old_vb & ~vb_1) begin
                total_v <= lines + 10'd1;
                shown <= seen;
                lines <= 10'd0;
                seen <= 10'd1;
            end
            if (vs_left != 2'd0)
                vs_left <= vs_left - 2'd1;
            // without a picture to follow, the one of the computer
            if (&lines ? old_vs & ~vs_1 : lines + 10'd1 == vs_place)
                vs_left <= 2'd2;
        end
        out_vs <= vs_left == 2'd0;
    end

    initial begin
        {old_pix, old_hs, old_hb, bank, x, line_vs, line_vb} = {4'b0110, 10'd0, 2'b11};
        {from, to, line_from, line_width} = {10'd176, 10'd816, 10'd176, 10'd640};
        {other, wide, big} = 8'd0;
        {sync, count, total, pos} = {3'd0, 11'd0, 11'd1600, 11'd0};
        {show, show_from, show_width, left, vs_1, vb_1} = {1'b0, 10'd176, 10'd640, 10'd156, 2'b11};
        {h, second_1, addr, hs_2, hb_2, second_2, second_3} = {10'd0, 1'b0, 10'd0, 2'b11, 2'b00};
        {out_hs, out_vs, out_hb, out_vb} = 4'b1111;
        {lines, total_v, shown, seen, old_vb, old_vs} = {10'd0, 10'd558, 10'd450, 10'd0, 2'b00};
        {above, vs_place, vs_left} = {10'd50, 10'd508, 2'd0};
    end

endmodule
