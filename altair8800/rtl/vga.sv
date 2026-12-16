// 800 x 600 at 56 Hz, with a dot clock of 36 MHz

module vga(
    input clk,
    input reset,

    output reg [10:0] col,
    output reg [9:0] row,
    output reg hsync,
    output reg vsync,
    output reg hblank,
    output reg vblank
);

    always @(posedge clk)
        if (reset) begin
            col <= 11'd0;
            row <= 10'd0;
            hsync <= 1'b0;
            vsync <= 1'b0;
            hblank <= 1'b1;
            vblank <= 1'b1;
        end else begin
            col <= col == 11'd1023 ? 11'd0 : col + 11'd1;
            if (col == 11'd1023)
                row <= row == 10'd624 ? 10'd0 : row + 10'd1;

            hsync <= col >= 11'd824 & col < 11'd896;
            hblank <= col >= 11'd800;
            vsync <= row >= 10'd601 & row < 10'd603;
            vblank <= row >= 10'd600;
        end

endmodule
