// 40x25 characters of 8x8 dots, as the M60719 makes them. PAL raster of 568x312 dots, or NTSC
// raster of 456x262. The MZ-1500 adds a plane of characters of 8 colors, the PCG.

module video(
    input clk, // 10 times the CPU
    input ntsc,

    output [10:0] char_addr, // the text and, in the second half of a cell, the PCG
    input [7:0] attr,
    output [2:0] row,
    input [7:0] font,

    input pcg_on,
    input pcg_first, // over the characters
    input [23:0] pcg, // G, R, B
    output [2:0] code, // before the palette
    input [2:0] color,

    output char_clk, // the LOAD signal, it goes to the sound timer
    output blnk, // the CPU can use the video RAM
    output blnk_pcg, // the same for the memory of the PCG
    output hblk,
    output vblk,

    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb,
    output reg r,
    output reg g,
    output reg b
);

    wire [9:0] h_last = ntsc ? 10'd455 : 10'd567;
    wire [6:0] cell_last = ntsc ? 7'd56 : 7'd70;
    wire [8:0] v_last = ntsc ? 9'd261 : 9'd311;

    reg [2:0] div;
    reg [9:0] h;
    reg [8:0] v;

    initial begin
        div = 3'd0;
        h = 10'd0;
        v = 9'd0;
    end

    // A NTSC dot is 5 clocks. 22 dots out of the picture have 4, for a line of 63.7 us
    wire short_dot = h >= 10'd322 & h < 10'd344;
    wire dot = div == (ntsc & ~short_dot ? 3'd4 : 3'd3);
    wire last = h == h_last;

    // the character that starts in the next cell
    wire cell_end = h[9:3] == cell_last;
    wire [6:0] cell_next = cell_end ? 7'd0 : h[9:3] + 7'd1;
    wire [8:0] line = ~cell_end ? v : v == v_last ? 9'd0 : v + 9'd1;
    wire [4:0] text_row = line[7:3];

    assign char_addr[10] = h[2];
    assign char_addr[9:0] = {text_row, 5'd0} + {2'd0, text_row, 3'd0} + {3'd0, cell_next};
    assign row = line[2:0];

    reg [7:0] text_font;
    reg [7:0] text_attr;
    reg [7:0] shift;
    reg [7:0] attr_now;
    reg [7:0] pcg_g;
    reg [7:0] pcg_r;
    reg [7:0] pcg_b;

    always @(posedge clk) begin
        div <= dot ? 3'd0 : div + 3'd1;
        if (dot) begin
            h <= last ? 10'd0 : h + 10'd1;
            if (last)
                v <= v == v_last ? 9'd0 : v + 9'd1;

            if (h[2:0] == 3'd3) begin
                text_font <= font;
                text_attr <= attr;
            end
            if (&h[2:0]) begin
                shift <= text_font;
                attr_now <= text_attr;
                {pcg_g, pcg_r, pcg_b} <= pcg_on & attr[3] ? pcg : 24'd0;
            end else begin
                shift <= {shift[6:0], 1'b0};
                pcg_g <= {pcg_g[6:0], 1'b0};
                pcg_r <= {pcg_r[6:0], 1'b0};
                pcg_b <= {pcg_b[6:0], 1'b0};
            end
        end
    end

    assign char_clk = h[2];
    assign hblk = h >= 10'd320;
    assign vblk = v >= 9'd200;
    // it ends 19 dots before the picture starts in PAL
    assign blnk = h >= 10'd320 & h < (ntsc ? 10'd443 : 10'd549);
    assign blnk_pcg = h >= 10'd330 & h < 10'd443;

    // attribute: set, GRB of the dots, unused, GRB of the background
    wire [2:0] pcg_dot = {pcg_g[7], pcg_r[7], pcg_b[7]};
    wire pcg_show = |pcg_dot & (pcg_first | ~shift[7]);
    assign code = pcg_show ? pcg_dot : shift[7] ? attr_now[6:4] : attr_now[2:0];

    always @(posedge clk) begin
        hb <= hblk;
        vb <= vblk;
        hs <= ~(ntsc ? h >= 10'd360 & h < 10'd392 : h >= 10'd400 & h < 10'd440);
        vs <= ~(ntsc ? v >= 9'd221 & v < 9'd224 : v >= 9'd245 & v < 9'd248);
        {g, r, b} <= hblk | vblk ? 3'd0 : color;
    end

endmodule
