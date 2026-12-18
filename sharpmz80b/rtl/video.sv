// 40x25 or 80x25 characters of 8x8 dots and 320x200 graphics, in a raster of 1024x260 dots

module video(
    input clk, // twice the dot clock

    input wide, // 80 characters
    output [10:0] char_addr,
    output [2:0] row,
    input [7:0] font,
    output [12:0] dots_addr,
    input [7:0] dots,

    input enable,
    input reverse,

    output [8:0] divider, // clock of 8 MHz and its divisions
    output hblk,
    output vblk,

    output hs,
    output vs,
    output pixel
);

    localparam V_TOTAL = 9'd260;

    reg dot;
    reg [9:0] h;
    reg [8:0] v;

    initial begin
        dot = 1'b0;
        h = 10'd0;
        v = 9'd0;
    end

    wire [8:0] v_next = v == V_TOTAL - 9'd1 ? 9'd0 : v + 9'd1;

    // the 8 dots that start in the next cell
    wire [6:0] cell_next = h[9:3] + 7'd1;
    wire [8:0] line = &h[9:3] ? v_next : v;
    wire [4:0] text_row = line[7:3];
    wire [10:0] row_40 = {1'b0, text_row, 5'd0} + {3'd0, text_row, 3'd0};

    assign char_addr = wide ? {row_40[9:0], 1'b0} + {4'd0, cell_next} : row_40 + {5'd0, cell_next[6:1]};
    assign row = line[2:0];
    assign dots_addr = {line[7:0], 5'd0} + {2'd0, line[7:0], 3'd0} + {7'd0, cell_next[6:1]};

    function [7:0] twice(input [3:0] d);
        twice = {d[3], d[3], d[2], d[2], d[1], d[1], d[0], d[0]};
    endfunction

    reg [7:0] text; // the first dot is bit 7
    reg [7:0] graph; // the first dot is bit 0

    always @(posedge clk) begin
        dot <= ~dot;
        if (dot) begin
            h <= h + 10'd1;
            if (&h)
                v <= v_next;
            if (&h[2:0]) begin
                text <= wide ? font : twice(cell_next[0] ? font[3:0] : font[7:4]);
                graph <= twice(cell_next[0] ? dots[7:4] : dots[3:0]);
            end else begin
                text <= {text[6:0], 1'b0};
                graph <= {1'b0, graph[7:1]};
            end
        end
    end

    assign divider = h[9:1];
    assign hblk = h >= 10'd640;
    assign vblk = v >= 9'd200;

    assign hs = ~(h >= 10'd752 & h < 10'd832);
    assign vs = ~(v >= 9'd220 & v < 9'd223);
    assign pixel = ~hblk & ~vblk & enable & ((text[7] | graph[0]) ^ reverse);

endmodule
