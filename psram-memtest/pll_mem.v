// PSRAM PLL: 12 MHz -> VCO 1296 MHz (fixed by the 96 ps phase step),
// c0 = clk_mem and c1 = clk_cap at 1296 / 12 = 108 MHz, c2 = c0 two VCO
// cycles (1.54 ns) later for PSRAM_CLK (not in the scan chain: kept at any k). pll_ctrl.sv
// rewrites the C0/C1 dividers through the scan chain and steps the phase of
// C1; the qsf keeps the counter order (c1 must stay physical C1).

module pll_mem (
    input inclk0,
    input areset,
    output c0,
    output c1,
    output c2,
    output locked,

    input scanclk,
    input scanclkena,
    input scandata,
    output scandataout,
    input configupdate,
    output scandone,

    input [2:0] phasecounterselect,
    input phaseupdown,
    input phasestep,
    output phasedone
);

wire [4:0] clk;
assign c0 = clk[0];
assign c1 = clk[1];
assign c2 = clk[2];

altpll #(
    .bandwidth_type("AUTO"),
    .clk0_divide_by(1),
    .clk0_duty_cycle(50),
    .clk0_multiply_by(9),
    .clk0_phase_shift("0"),
    .clk1_divide_by(1),
    .clk1_duty_cycle(50),
    .clk1_multiply_by(9),
    .clk1_phase_shift("0"),
    .clk2_divide_by(1),
    .clk2_duty_cycle(50),
    .clk2_multiply_by(9),
    .clk2_phase_shift("1543"),
    .compensate_clock("CLK0"),
    .inclk0_input_frequency(83333),
    .intended_device_family("Cyclone 10 LP"),
    .lpm_type("altpll"),
    .operation_mode("NORMAL"),
    .pll_type("AUTO"),
    .port_areset("PORT_USED"),
    .port_inclk0("PORT_USED"),
    .port_locked("PORT_USED"),
    .port_clk0("PORT_USED"),
    .port_clk1("PORT_USED"),
    .port_clk2("PORT_USED"),
    .port_clk3("PORT_UNUSED"),
    .port_clk4("PORT_UNUSED"),
    .port_scanclk("PORT_USED"),
    .port_scanclkena("PORT_USED"),
    .port_scandata("PORT_USED"),
    .port_scandataout("PORT_USED"),
    .port_configupdate("PORT_USED"),
    .port_scandone("PORT_USED"),
    .port_phasecounterselect("PORT_USED"),
    .port_phaseupdown("PORT_USED"),
    .port_phasestep("PORT_USED"),
    .port_phasedone("PORT_USED"),
    .self_reset_on_loss_lock("OFF"),
    .vco_frequency_control("MANUAL_PHASE"),
    .vco_phase_shift_step(96),
    .width_clock(5),
    .width_phasecounterselect(3))
altpll_component(
    .inclk({1'b0, inclk0}),
    .areset(areset),
    .clk(clk),
    .locked(locked),
    .scanclk(scanclk),
    .scanclkena(scanclkena),
    .scandata(scandata),
    .scandataout(scandataout),
    .configupdate(configupdate),
    .scandone(scandone),
    .phasecounterselect(phasecounterselect),
    .phaseupdown(phaseupdown),
    .phasestep(phasestep),
    .phasedone(phasedone)
);

endmodule
