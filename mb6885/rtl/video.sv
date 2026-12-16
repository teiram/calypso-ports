// 32 x 24 characters or 256 x 192 dots, 384 x 262 dots in total at 60 Hz

module video(
    input clk,
    input ce,

    input color_on,
    input reverse,
    input bitmap,
    input [3:0] bitmap_bank,

    output reg [13:0] ram_addr,
    input [7:0] ram_data,
    output [9:0] color_addr,
    input [7:0] color_data,
    output [10:0] font_addr,
    input [7:0] font_data,

    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb,
    output r,
    output g,
    output b
);

    reg [8:0] h;
    reg [8:0] v;

    reg [7:0] chr;
    reg [7:0] shift;
    reg [7:0] attr;
    reg [2:0] pixel;

    wire [9:0] char_pos = {v[7:3], h[7:3]};
    wire [13:0] bitmap_base = 14'h0900 + {1'b0, bitmap_bank, 9'd0};

    assign color_addr = char_pos;
    assign font_addr = {chr, v[2:0]};
    assign {g, r, b} = pixel;

    always @(posedge clk)
        if (ce) begin
            // one column ahead of the picture
            case (h[2:0])
                3'd0: ram_addr <= 14'h0100 + {4'd0, char_pos};
                3'd2: chr <= ram_data;
                3'd3: ram_addr <= bitmap_base + {1'b0, v[7:0], h[7:3]};
                default: ;
            endcase

            if (&h[2:0]) begin
                shift <= bitmap ? ram_data : font_data;
                attr <= color_on ? color_data : 8'h07;
                hb <= h >= 9'd256;
                vb <= v >= 9'd192;
            end else begin
                shift <= {shift[6:0], 1'b0};
            end

            if (h == 9'd383) begin
                h <= 9'd0;
                v <= v == 9'd261 ? 9'd0 : v + 9'd1;
            end else begin
                h <= h + 9'd1;
            end

            // in the centre of what a monitor shows of 640 x 480
            if (h == 9'd297) begin
                hs <= 1'b0;
                if (v == 9'd221)
                    vs <= 1'b0;
                if (v == 9'd224)
                    vs <= 1'b1;
            end
            if (h == 9'd325)
                hs <= 1'b1;
        end

    always @(*)
        if (hb | vb)
            pixel = 3'd0;
        else
            pixel = shift[7] ^ reverse ? attr[2:0] : attr[6:4];

endmodule
