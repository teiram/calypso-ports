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

# Independent domains: SPI_SCK, the core (pll), the pixel clock and the PSRAM
# clock (pll_video clk[0] and clk[1]). They only meet through synchronisers and
# dual-clock RAMs; the rest of the buses between them are stable when sampled.
set video_base pll_video|altpll_component|auto_generated|pll1

# PSRAM_CLK = clk_psram inverted, through an ALTDDIO_OUT (common/psram/psram.sv)
create_generated_clock -name psram_clk -source [get_pins ${video_base}|clk\[1\]] -invert [get_ports PSRAM_CLK]

set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks ${pll_base}|clk[*]] \
	-group [get_clocks ${video_base}|clk\[0\]] \
	-group [get_clocks [list ${video_base}|clk\[1\] psram_clk]]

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
# Read side (SDRAM_DQ driven by the SDRAM, sampled on clk[0]).
set_input_delay -clock [get_clocks ${pll_base}|clk[0]] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks ${pll_base}|clk[0]] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

# Write side. -max 1.5 models the SDRAM access time; -min 1.0 models the SDRAM
# hold time (tDH ~1ns). NOTE on polarity: a MORE negative -min TIGHTENS hold
# (the -min delay is subtracted from the data required time), so relaxing hold
# means making -min MORE positive. -0.8 failed on ports generating SDRAM_CLK in
# fabric (`assign SDRAM_CLK = clk_sys`); 1.0 passes on all corners.
set_output_delay -clock [get_clocks ${pll_base}|clk[0]] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks ${pll_base}|clk[0]] -reference_pin [get_ports {SDRAM_CLK}] -min 1.0 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

set_false_path -to [get_ports {SDRAM_CLK}]

# ---- PSRAM -------------------------------------------------------------------
# the chip samples SIO and CE# on the rising edge of PSRAM_CLK (tSP, tHD 2 ns)
set_output_delay -clock psram_clk -max  2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
set_output_delay -clock psram_clk -min -2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
# reads: fixed capture checked on the board (common/psram/readme.md)
set_false_path -from [get_ports {PSRAM_SIO[*]}]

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

# The TG68K kernel only advances on clk16_en_p, every second clk_sys
set_multicycle_path -setup -end 2 -from [get_keepers {*TG68KdotC_Kernel*}] -to [get_keepers {*TG68KdotC_Kernel*}]
set_multicycle_path -hold  -end 1 -from [get_keepers {*TG68KdotC_Kernel*}] -to [get_keepers {*TG68KdotC_Kernel*}]

# Peripheral reads follow the E clock: the CPU takes this register 5 or more
# clk_sys after the address
set_multicycle_path -setup -end 2 -to [get_keepers {*periph_din_reg*}]
set_multicycle_path -hold  -end 1 -to [get_keepers {*periph_din_reg*}]
