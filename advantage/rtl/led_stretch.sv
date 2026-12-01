// Stretches a one-clock event to a visible LED pulse.

module led_stretch #(
    parameter CLKS = 4_800_000           // 100 ms at 48 MHz
) (
    input clk,
    input event_in,
    output led
);

    reg [23:0] cnt = 24'd0;

    always @(posedge clk) begin
        if (event_in) cnt <= CLKS;
        else if (cnt != 24'd0) cnt <= cnt - 24'd1;
    end

    assign led = (cnt != 24'd0);

endmodule
