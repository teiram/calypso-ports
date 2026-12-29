// Alto mouse: the memory refresh task polls it once per line and gets one
// step in one of the axes, alternating between them.

module alto_mouse(
    input clk,
    input reset,

    input poll,
    input selected,
    output [15:0] bus_out,

    // y grows downwards, as in the screen
    input strobe,
    input signed [8:0] dx,
    input signed [8:0] dy
);

    localparam [3:0] MOVE_NONE = 4'h0;
    localparam [3:0] MOVE_UP = 4'h1;
    localparam [3:0] MOVE_DOWN = 4'h2;
    localparam [3:0] MOVE_LEFT = 4'h3;
    localparam [3:0] MOVE_RIGHT = 4'h6;

    reg signed [11:0] x;
    reg signed [11:0] y;
    reg axis_x;
    reg [3:0] move;

    always @(*) begin
        move = MOVE_NONE;
        if (axis_x) begin
            if (x > 0) move = MOVE_RIGHT;
            if (x < 0) move = MOVE_LEFT;
        end else begin
            if (y > 0) move = MOVE_DOWN;
            if (y < 0) move = MOVE_UP;
        end
    end

    assign bus_out = selected ? {12'hFFF, move} : 16'hFFFF;

    always @(posedge clk) begin
        if (poll & (x != 0 | y != 0)) begin
            axis_x <= ~axis_x;
            case (move)
                MOVE_RIGHT: x <= x - 12'sd1;
                MOVE_LEFT: x <= x + 12'sd1;
                MOVE_DOWN: y <= y - 12'sd1;
                MOVE_UP: y <= y + 12'sd1;
                default: ;
            endcase
        end
        if (strobe) begin
            x <= x + dx;
            y <= y + dy;
        end
        if (reset) begin
            x <= 12'sd0;
            y <= 12'sd0;
            axis_x <= 1'b0;
        end
    end

endmodule
