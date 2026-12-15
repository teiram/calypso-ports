#===============================================================================
# Canonical timing constraints for Calypso CYC1000 (Cyclone 10 LP 10CL025YU256C8G)
#
# This file is the canonical SDC for the calypso ports. It covers the common
# cases (SPI host interface, SDRAM, VGA, I2S, LEDs, async audio) and should be
# copied into each port and adapted:
#
#   1. `pll_base`  - the PLL instance name in the top level. Most ports use
#      "pll"; ports with several PLLs (e.g. c64) need one group per PLL.
#   2. `CLOCK_50`  - only ports that actually use CLOCK_50 as a source clock
#      (and do not feed the PLL from it) should keep the guarded block.
#   3. Ports that do not exist in a given top level are harmless: get_ports on
#      a missing port returns an empty list and the constraint is a no-op.
#   4. Keep core-specific multicycle / false-path constraints AFTER the common
#      section (see footer), not inside it.
#
# Verification basis: amstrad-cpc passes with this set - setup Slow 85C
# +0.726ns / Slow 0C +2.463ns / Fast 0C +6.503ns, hold Slow 85C +0.401ns /
# Slow 0C +0.385ns / Fast 0C +0.139ns, all TNS 0.000. Only the altera_
# reserved_* JTAG pins remain unconstrained.
#===============================================================================

set pll_base pll|altpll_component|auto_generated|pll1

# ---- Clocks -----------------------------------------------------------------

create_clock -name {CLK12M}  -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

# Optional 50 MHz reference (only used by some ports, see header note 2).
if {[llength [get_ports {CLOCK_50}]]} {
	create_clock -name {CLOCK_50} -period 20.000 [get_ports {CLOCK_50}]
}

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

# ---- Clock groups ------------------------------------------------------------

# SPI_SCK and CLOCK_50 are asynchronous to the core PLL clocks.
set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks ${pll_base}|clk[*]]

if {[llength [get_ports {CLOCK_50}]]} {
	set_clock_groups -asynchronous \
		-group [get_clocks {CLOCK_50}] \
		-group [get_clocks ${pll_base}|clk[*]]
}

# ---- SPI host interface ------------------------------------------------------
# The host MCU drives the SPI inputs on the falling edge of SPI_SCK and the
# FPGA samples them on the rising edge; the FPGA drives SPI_DO on the falling
# edge. user_io.v / data_io.v clock all SPI registers from spi_sck.
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {CONF_DATA0}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS2}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS3}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS4}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# ---- SDRAM -------------------------------------------------------------------
# The controller runs on clk[1] (96 MHz), the chip on clk[2] (7.5 ns later), the
# machine on clk[0] (48 MHz). Read data is taken one clk[1] period after the first edge
# that could see it.
set_input_delay -clock [get_clocks ${pll_base}|clk[2]] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks ${pll_base}|clk[2]] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]
set_output_delay -clock [get_clocks ${pll_base}|clk[2]] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n*}]
set_output_delay -clock [get_clocks ${pll_base}|clk[2]] -reference_pin [get_ports {SDRAM_CLK}] -min 1.0 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n*}]
set_multicycle_path -setup -end 2 -from [get_clocks ${pll_base}|clk[2]] -to [get_clocks ${pll_base}|clk[1]]
set_multicycle_path -hold -end 1 -from [get_clocks ${pll_base}|clk[2]] -to [get_clocks ${pll_base}|clk[1]]
set_false_path -to [get_ports {SDRAM_CLK}]
set_false_path -to [get_ports {SDRAM_CKE}]

# ---- Pins where timing is irrelevant -----------------------------------------
# VGA: the signals only need to arrive together, delay is not important.
set_false_path -to [get_ports {VGA_*}]

# I2S audio DAC: BCLK/LRCK/DATA are clocked by the DAC itself; the signals only
# need to be coherent, no external setup/hold requirement to enforce.
set_false_path -to [get_ports {I2S_BCK}]
set_false_path -to [get_ports {I2S_LRCK}]
set_false_path -to [get_ports {I2S_DATA}]

# LEDs and slow MCU control outputs.
set_false_path -to [get_ports {LED[*]}]
set_false_path -to [get_ports {MCU_MOTOR_OUT}]

# Sigma-delta DACs / analog audio outputs.
set_false_path -to [get_ports {AUDIO_L}]
set_false_path -to [get_ports {AUDIO_R}]

# ---- Asynchronous inputs ------------------------------------------------------
# Tape/audio and UART inputs are asynchronous to the core clocks; they are
# sampled through synchronizer chains.
set_false_path -from [get_ports {AUDIO_IN}]
set_false_path -from [get_ports {MCU_AUDIO_IN}]
set_false_path -from [get_ports {UART_RX}]

# ---- Core-specific constraints (multicycle paths, etc.) go here --------------

# 6809: the registers change with E falling, the shortest quarter of a cycle is three
# clocks, and nothing uses the address or the data before one has passed. The data bus is
# latched two clocks before the end of the cycle.
foreach cpu {main_cpu sub_cpu} {
	set regs [get_registers "fm7_sys:fm7_sys|fm7_core:core|mc6809s:${cpu}|mc6809i:corecpu|*"]
	set dlat [get_registers "fm7_sys:fm7_sys|fm7_core:core|mc6809s:${cpu}|d_lat*"]
	set_multicycle_path -setup -end 3 -from $regs
	set_multicycle_path -hold -end 2 -from $regs
	set_multicycle_path -setup -end 2 -from $dlat
	set_multicycle_path -hold -end 1 -from $dlat
}
