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
# Verified with amstrad-cpc and coco2, which drive SDRAM_CLK from clk[1], 2 ns earlier
# than clk[0]: setup and hold are met in every corner.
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
# SDRAM_CLK is clk[1], 2 ns earlier than clk[0], the clock of the controller.
set sdram_clk ${pll_base}|clk[1]

# Read side (SDRAM_DQ driven by the SDRAM, sampled on clk[0]).
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

# The data is taken at the second edge of clk[0] after the one of SDRAM_CLK.
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks ${pll_base}|clk[0]] -setup -end 2

# Write side: 1.5 ns is the setup time of the SDRAM and 0.8 ns its hold time, as a
# negative -min. Don't raise it if hold fails: move SDRAM_CLK earlier.
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

set_false_path -to [get_ports {SDRAM_CLK}]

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
# Clocks made by logic: the counter of 12 MHz, and the latches of the sprites, which change on
# the falling edge of the clock of 24 MHz
set clk_24 [get_pins ${pll_base}|clk\[3\]]
create_generated_clock -name clk_12m -source $clk_24 -divide_by 2 \
	[get_registers {dkong_top:dkong|dkong_hv_count:hv|H_CNT_r[0]}]
create_generated_clock -name clk_3e -source $clk_24 -edges {2 4 6} \
	[get_registers {dkong_top:dkong|dkong_obj:obj|CLK_3E}]
create_generated_clock -name clk_4l -source $clk_24 -edges {2 14 18} \
	[get_registers {dkong_top:dkong|dkong_obj:obj|CLK_4L}]
create_generated_clock -name clk_5f2_0 -source $clk_24 -edges {2 50 66} \
	[get_registers {dkong_top:dkong|dkong_obj:obj|W_5F2_Q[0]}]
create_generated_clock -name clk_5f2_1 -source $clk_24 -edges {2 50 66} \
	[get_registers {dkong_top:dkong|dkong_obj:obj|W_5F2_Q[1]}]
create_generated_clock -name clk_5f2_2 -source $clk_24 -edges {2 50 66} \
	[get_registers {dkong_top:dkong|dkong_obj:obj|W_5F2_Q[2]}]
# The data of this latch changes one clock of 24 MHz after it closes
set_multicycle_path -hold -start 1 -from [get_registers {dkong_top:dkong|dkong_obj:obj|W_HD[*]}] \
	-to [get_registers {dkong_top:dkong|dkong_obj:obj|W_6H_Q[*]}]
