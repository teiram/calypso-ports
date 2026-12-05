// System PLL: 12 MHz -> 25.2 MHz (video, OSD, io controller)

module pll_sys (
    input inclk0,
    output c0,
    output locked
);

wire [4:0] clk;
assign c0 = clk[0];

altpll #(
    .bandwidth_type("AUTO"),
    .clk0_divide_by(10),
    .clk0_duty_cycle(50),
    .clk0_multiply_by(21),
    .clk0_phase_shift("0"),
    .compensate_clock("CLK0"),
    .inclk0_input_frequency(83333),
    .intended_device_family("Cyclone 10 LP"),
    .lpm_type("altpll"),
    .operation_mode("NORMAL"),
    .pll_type("AUTO"),
    .port_areset("PORT_UNUSED"),
    .port_inclk0("PORT_USED"),
    .port_locked("PORT_USED"),
    .port_clk0("PORT_USED"),
    .port_clk1("PORT_UNUSED"),
    .port_clk2("PORT_UNUSED"),
    .port_clk3("PORT_UNUSED"),
    .port_clk4("PORT_UNUSED"),
    .self_reset_on_loss_lock("OFF"),
    .width_clock(5))
altpll_component(
    .inclk({1'b0, inclk0}),
    .clk(clk),
    .locked(locked)
);

endmodule
