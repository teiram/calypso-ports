// Vertical blanking from a display enable that covers both directions: it starts when a
// whole line goes by without picture.

module vblank_gen #(
    // clocks in a line
    parameter LINE = 2400)
(
    input clk,
    input de,
    output vblank
);

    reg [$clog2(LINE + 1)-1:0] cnt = '0;
    wire idle = cnt == LINE;

    assign vblank = idle & ~de;

    always @(posedge clk)
        if (de)
            cnt <= '0;
        else if (~idle)
            cnt <= cnt + 1'd1;

endmodule
