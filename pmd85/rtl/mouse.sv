// Quadrature mouse. It moves a step at most per interrupt, that is when the programs read it.

module mouse(
    input clk,
    input reset,

    input strobe,
    input signed [8:0] x, // right
    input signed [8:0] y, // up
    input [1:0] buttons,

    input step,
    output [7:0] data
);

    reg signed [9:0] left_x;
    reg signed [9:0] left_y;
    reg [1:0] qx;
    reg [1:0] qy;

    function signed [9:0] limit(input signed [10:0] v);
        limit = v > 11'sd255 ? 10'sd255 : v < -11'sd255 ? -10'sd255 : v[9:0];
    endfunction

    assign data = {buttons[1], buttons[0], 2'b00, qx[0], qx[1], qy[1], qy[0]};

    always @(posedge clk) begin
        if (reset) begin
            left_x <= 10'sd0;
            left_y <= 10'sd0;
            qx <= 2'd0;
            qy <= 2'd0;
        end else if (strobe) begin
            left_x <= limit(left_x + x);
            left_y <= limit(left_y + y);
        end else if (step) begin
            if (left_x != 10'sd0) begin
                left_x <= left_x[9] ? left_x + 10'sd1 : left_x - 10'sd1;
                qx <= {qx[0] ^ ~left_x[9], qx[1] ^ left_x[9]};
            end
            if (left_y != 10'sd0) begin
                left_y <= left_y[9] ? left_y + 10'sd1 : left_y - 10'sd1;
                qy <= {qy[0] ^ ~left_y[9], qy[1] ^ left_y[9]};
            end
        end
    end

endmodule
