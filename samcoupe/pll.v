// pll: 96 MHz, the same 7.5 ns later for the data of the SDRAM, and 48 MHz, from 12 MHz
`timescale 1 ps / 1 ps
module pll (
	input inclk0,
	output c0,
	output c1,
	output c2,
	output locked
);
	wire [4:0] clk;
	assign c0 = clk[0];
	assign c1 = clk[1];
	assign c2 = clk[2];
	altpll altpll_component (
		.inclk({1'b0, inclk0}),
		.clk(clk),
		.locked(locked),
		.areset(1'b0),
		.clkena({6{1'b1}}),
		.clkswitch(1'b0),
		.configupdate(1'b0),
		.extclkena({4{1'b1}}),
		.fbin(1'b1),
		.pfdena(1'b1),
		.phasecounterselect({4{1'b1}}),
		.phasestep(1'b1),
		.phaseupdown(1'b1),
		.pllena(1'b1),
		.scanaclr(1'b0),
		.scanclk(1'b0),
		.scanclkena(1'b1),
		.scandata(1'b0),
		.scanread(1'b0),
		.scanwrite(1'b0)
	);
	defparam
		altpll_component.clk0_multiply_by = 8,
		altpll_component.clk0_divide_by = 1,
		altpll_component.clk0_duty_cycle = 50,
		altpll_component.clk0_phase_shift = "0",
		altpll_component.clk1_multiply_by = 8,
		altpll_component.clk1_divide_by = 1,
		altpll_component.clk1_duty_cycle = 50,
		altpll_component.clk1_phase_shift = "7500",
		altpll_component.clk2_multiply_by = 4,
		altpll_component.clk2_divide_by = 1,
		altpll_component.clk2_duty_cycle = 50,
		altpll_component.clk2_phase_shift = "0",
		altpll_component.bandwidth_type = "AUTO",
		altpll_component.compensate_clock = "CLK0",
		altpll_component.inclk0_input_frequency = 83333,
		altpll_component.intended_device_family = "Cyclone 10 LP",
		altpll_component.lpm_type = "altpll",
		altpll_component.operation_mode = "NORMAL",
		altpll_component.pll_type = "AUTO",
		altpll_component.port_inclk0 = "PORT_USED",
		altpll_component.port_inclk1 = "PORT_UNUSED",
		altpll_component.port_locked = "PORT_USED",
		altpll_component.port_areset = "PORT_UNUSED",
		altpll_component.port_pllena = "PORT_UNUSED",
		altpll_component.port_pfdena = "PORT_UNUSED",
		altpll_component.port_clkswitch = "PORT_UNUSED",
		altpll_component.port_scanclk = "PORT_UNUSED",
		altpll_component.port_phasestep = "PORT_UNUSED",
		altpll_component.port_configupdate = "PORT_UNUSED",
		altpll_component.self_reset_on_loss_lock = "OFF",
		altpll_component.width_clock = 5,
		altpll_component.port_clk0 = "PORT_USED",
		altpll_component.port_clk1 = "PORT_USED",
		altpll_component.port_clk2 = "PORT_USED",
		altpll_component.port_clk3 = "PORT_UNUSED",
		altpll_component.port_clk4 = "PORT_UNUSED",
		altpll_component.port_extclk0 = "PORT_UNUSED",
		altpll_component.port_extclk1 = "PORT_UNUSED";
endmodule
