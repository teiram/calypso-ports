// MZ-1X03 analog joystick, moved by a digital one. Each line is low after the vertical
// blanking starts, for a time that gives the position of an axis. The rest of the frame it is
// low when its button is pressed.

module joystick(
    input clk, // 35.45 MHz
    input vblk,
    input [5:0] pad, // button 2, button 1, up, down, left, right
    output reg [1:0] lines // Y, X
);

    localparam US = 35;
    localparam FIRST = US*40;
    localparam MIDDLE = US*1120;
    localparam LAST = US*2300;

    reg [16:0] cnt;
    wire [16:0] x = pad[1] ? FIRST : pad[0] ? LAST : MIDDLE;
    wire [16:0] y = pad[3] ? FIRST : pad[2] ? LAST : MIDDLE;

    always @(posedge clk) begin
        if (~vblk)
            cnt <= 17'd0;
        else if (~&cnt)
            cnt <= cnt + 17'd1;
        lines <= vblk ? {cnt >= y, cnt >= x} : ~pad[5:4];
    end

endmodule
