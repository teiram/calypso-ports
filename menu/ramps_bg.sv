// Test background for the dither: vertical ramps of grey, red, green and blue, 40 pixels
// wide, repeated four times, so that every quarter of the screen shows all of them.

module ramps_bg(
    input clk,
    input [9:0] hc,
    input [8:0] vc,
    // only the darkest quarter of the range
    input dark,

    output reg [7:0] r,
    output reg [7:0] g,
    output reg [7:0] b
);

    reg [5:0] px = 6'd0;
    reg [1:0] bar = 2'd0;

    always @(posedge clk) begin
        if (hc == 10'd1) begin
            px <= 6'd0;
            bar <= 2'd0;
        end else if (px == 6'd39) begin
            px <= 6'd0;
            bar <= bar + 2'd1;
        end else begin
            px <= px + 6'd1;
        end
    end

    // the picture starts at line 2
    wire [8:0] line = vc - 9'd2;
    wire [7:0] level = vc < 9'd2 ? 8'd0 : line[8] ? 8'hff : line[7:0];
    wire [7:0] value = dark ? {2'b00, level[7:2]} : level;

    always @(posedge clk) begin
        r <= bar == 2'd0 || bar == 2'd1 ? value : 8'd0;
        g <= bar == 2'd0 || bar == 2'd2 ? value : 8'd0;
        b <= bar == 2'd0 || bar == 2'd3 ? value : 8'd0;
    end

endmodule
