// 40x25 characters of 8x8 dots, in a raster of 512x260 dots

module video(
    input clk, // 4 times the dot clock

    input [7:0] scroll, // in units of 8 characters
    output [10:0] char_addr,
    output [2:0] row,
    input [7:0] font,

    input enable,
    input reverse,

    output [7:0] divider, // clock of 4 MHz and its divisions
    output hblk,
    output vblk,

    output hs,
    output vs,
    output hb,
    output vb,
    output pixel
);

    localparam V_TOTAL = 9'd260;

    reg [1:0] div;
    reg [8:0] h;
    reg [8:0] v;

    initial begin
        div = 2'd0;
        h = 9'd0;
        v = 9'd0;
    end

    wire dot = &div;
    wire [8:0] v_next = v == V_TOTAL - 9'd1 ? 9'd0 : v + 9'd1;

    // the character that starts in the next cell
    wire [5:0] cell_next = h[8:3] + 6'd1;
    wire [8:0] line = &h[8:3] ? v_next : v;
    wire [4:0] text_row = line[7:3];

    assign char_addr = {1'b0, text_row, 5'd0} + {3'd0, text_row, 3'd0} + {5'd0, cell_next} + {scroll, 3'd0};
    assign row = line[2:0];

    reg [7:0] shift;

    always @(posedge clk) begin
        div <= div + 2'd1;
        if (dot) begin
            h <= h + 9'd1;
            if (&h)
                v <= v_next;
            shift <= &h[2:0] ? font : {shift[6:0], 1'b0};
        end
    end

    assign divider = h[7:0];
    assign hblk = h >= 9'd320;
    assign vblk = v >= 9'd200;

    assign hb = hblk;
    assign vb = vblk;
    assign hs = ~(h >= 9'd376 & h < 9'd416);
    assign vs = ~(v >= 9'd220 & v < 9'd223);
    assign pixel = ~hblk & ~vblk & enable & (shift[7] ^ reverse);

endmodule
