// 40x25 or 80x25 characters of 8x8 dots and 320x200 (MZ-80B) or 640x200 (MZ-2000) graphics, in a
// raster of 1024x260 dots. The graphics come from the SDRAM in groups of 4 bytes of each page.

module video(
    input clk, // twice the dot clock

    input mz2000,
    input wide, // 80 characters
    output [10:0] char_addr,
    output [2:0] row,
    input [7:0] font,
    output reg graph_rd,
    output reg [13:2] graph_addr,
    input [127:0] graph_group, // the byte of each page and one unused, 4 times

    input enable,
    input reverse,
    input [2:0] pages, // shown
    input graph_off, // in the monitor of the computer
    input graph_first, // before the characters
    input [2:0] char_color, // green, red, blue
    input [2:0] back_color,

    output [8:0] divider, // clock of 8 MHz and its divisions
    output hblk,
    output vblk,

    output hs,
    output vs,
    output pixel, // in the monitor of the computer
    output [2:0] color,
    output ce_dot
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

    // a group is read while the one before is on the screen
    wire [4:0] group_next = mz2000 ? h[9:5] + 5'd1 : {1'b0, h[9:6] + 4'd1};
    wire group_end = &h[4:0] & (mz2000 | h[5]);
    wire [4:0] group_last = mz2000 ? 5'd19 : 5'd9;
    wire [4:0] group_read = group_next + 5'd1;
    wire next_line = mz2000 ? &group_next : &group_next[3:0];
    wire [8:0] read_line = &h[9:3] | ~next_line ? line : v_next;
    wire [4:0] read_group = next_line ? 5'd0 : group_read;
    wire [11:0] line_40 = {1'b0, read_line[7:0], 3'd0} + {3'd0, read_line[7:0], 1'd0}; // in groups

    reg [127:0] group;
    wire new_group = mz2000 ? cell_next[1:0] == 2'd0 : cell_next[2:0] == 3'd0;
    wire [127:0] source = new_group ? graph_group : group;
    wire [1:0] byte_next = mz2000 ? cell_next[1:0] : cell_next[2:1];
    wire [31:0] bytes = source[{byte_next, 5'd0} +: 32];

    function [7:0] twice(input [3:0] d);
        twice = {d[3], d[3], d[2], d[2], d[1], d[1], d[0], d[0]};
    endfunction

    reg [7:0] text; // the first dot is bit 7
    // the first dot is bit 0
    reg [7:0] graph[3];

    function [7:0] dots(input [7:0] d);
        dots = mz2000 ? d : twice(cell_next[0] ? d[7:4] : d[3:0]);
    endfunction

    always @(posedge clk) begin
        dot <= ~dot;
        graph_rd <= 1'b0;
        if (dot) begin
            h <= h + 10'd1;
            if (&h)
                v <= v_next;
            if (group_end) begin
                group <= graph_group;
                graph_rd <= read_group <= group_last & read_line < 9'd200;
                graph_addr <= (mz2000 ? {line_40[10:0], 1'b0} : line_40) + {7'd0, read_group};
            end
            if (&h[2:0]) begin
                text <= wide ? font : twice(cell_next[0] ? font[3:0] : font[7:4]);
                graph[0] <= dots(bytes[7:0]);
                graph[1] <= dots(bytes[15:8]);
                graph[2] <= dots(bytes[23:16]);
            end else begin
                text <= {text[6:0], 1'b0};
                graph[0] <= {1'b0, graph[0][7:1]};
                graph[1] <= {1'b0, graph[1][7:1]};
                graph[2] <= {1'b0, graph[2][7:1]};
            end
        end
    end

    assign ce_dot = dot;
    assign divider = h[9:1];
    assign hblk = h >= 10'd640;
    assign vblk = v >= 9'd200;

    assign hs = ~(h >= 10'd752 & h < 10'd832);
    assign vs = ~(v >= 9'd220 & v < 9'd223);

    wire shown = ~hblk & ~vblk;
    wire [2:0] graph_dot = {graph[2][0], graph[1][0], graph[0][0]} & pages;
    wire [2:0] over_back = |graph_dot ? graph_dot : back_color;

    assign pixel = shown & enable & ((text[7] | (|graph_dot & ~graph_off)) ^ reverse);
    assign color = ~shown ? 3'd0 :
                   ~enable ? back_color :
                   text[7] & ~(graph_first & (|graph_dot)) ? char_color : over_back;

endmodule
