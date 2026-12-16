// 40x25 characters of 8x8 dots. PAL raster of 568x312 dots, as the M60719 makes it.

module video(
    input clk, // 4 times the dot clock

    output [9:0] char_addr,
    input [7:0] char,
    input [7:0] attr,
    output [2:0] row,
    input [7:0] font,

    output char_clk, // the LOAD signal, it goes to the sound timer
    output blnk, // the CPU can use the video RAM
    output hblk,
    output vblk,

    output hs,
    output vs,
    output hb,
    output vb,
    output r,
    output g,
    output b
);

    localparam H_TOTAL = 10'd568;
    localparam V_TOTAL = 9'd312;

    reg [1:0] div;
    reg [9:0] h;
    reg [8:0] v;

    initial begin
        div = 2'd0;
        h = 10'd0;
        v = 9'd0;
    end

    wire dot = &div;
    wire last = h == H_TOTAL - 10'd1;
    wire [9:0] h_next = last ? 10'd0 : h + 10'd1;
    wire [8:0] v_next = ~last ? v : v == V_TOTAL - 9'd1 ? 9'd0 : v + 9'd1;

    // the character that starts in the next cell
    wire [6:0] cell_next = h[9:3] == 7'd70 ? 7'd0 : h[9:3] + 7'd1;
    wire [8:0] line = h[9:3] == 7'd70 ? (v == V_TOTAL - 9'd1 ? 9'd0 : v + 9'd1) : v;
    wire [4:0] text_row = line[7:3];

    assign char_addr = {text_row, 5'd0} + {2'd0, text_row, 3'd0} + {3'd0, cell_next};
    assign row = line[2:0];

    reg [7:0] shift;
    reg [7:0] color;

    always @(posedge clk) begin
        div <= div + 2'd1;
        if (dot) begin
            h <= h_next;
            v <= v_next;
            if (&h[2:0]) begin
                shift <= font;
                color <= attr;
            end else begin
                shift <= {shift[6:0], 1'b0};
            end
        end
    end

    assign char_clk = h[2];
    assign hblk = h >= 10'd320;
    assign vblk = v >= 9'd200;
    // it ends 19 dots before the picture starts
    assign blnk = h >= 10'd320 & h < H_TOTAL - 10'd19;

    assign hb = hblk;
    assign vb = vblk;
    assign hs = ~(h >= 10'd400 & h < 10'd440);
    assign vs = ~(v >= 9'd245 & v < 9'd248);

    wire on = ~hblk & ~vblk;
    // attribute: set, GRB of the dots, unused, GRB of the background
    wire [2:0] grb = shift[7] ? color[6:4] : color[2:0];
    assign {g, r, b} = on ? grb : 3'd0;

endmodule
