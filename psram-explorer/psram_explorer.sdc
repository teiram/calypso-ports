#===============================================================================
# PSRAM explorer (Calypso CYC1000): based on common/template/machine.sdc
#===============================================================================

set sys_pll pll_sys|altpll_component|auto_generated|pll1
set mem_pll pll_mem|altpll_component|auto_generated|pll1

# ---- Clocks -----------------------------------------------------------------

create_clock -name {CLK12M}  -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

create_generated_clock -name clk_sys -source [get_pins "${sys_pll}|inclk\[0\]"] \
	-multiply_by 21 -divide_by 10 [get_pins "${sys_pll}|clk\[0\]"]

# The PSRAM clocks change at run time (VCO 1152-1296 MHz / k, 72-144 MHz):
# constrained at 144 MHz (above the chip's 133 MHz; at 162 MHz the 1.54 ns PSRAM_CLK
# delay leaves only T/4 of SIO hold). clk_cap moves in phase at run time; the
# capture logic keeps half a period on the crossing to clk_mem by design.
create_generated_clock -name clk_mem -source [get_pins "${mem_pll}|inclk\[0\]"] \
	-multiply_by 12 [get_pins "${mem_pll}|clk\[0\]"]
create_generated_clock -name clk_cap -source [get_pins "${mem_pll}|inclk\[0\]"] \
	-multiply_by 12 [get_pins "${mem_pll}|clk\[1\]"]
# clk_pin = clk_mem 2 VCO cycles later (1.54 ns at 1296 MHz, up to 1.74 ns), 80
# degrees at 144 MHz
create_generated_clock -name clk_pin -source [get_pins "${mem_pll}|inclk\[0\]"] \
	-multiply_by 12 -phase 80 [get_pins "${mem_pll}|clk\[2\]"]

# PSRAM_CLK = clk_pin inverted (ALTDDIO_OUT)
create_generated_clock -name psram_clk_pin -source [get_pins "${mem_pll}|clk\[2\]"] \
	-invert [get_ports {PSRAM_CLK}]

derive_clock_uncertainty

# ---- Clock groups ------------------------------------------------------------

# Crossings between these groups are synchronized (settings, phase steps,
# PLL reconfiguration) or display only (results)
set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks {CLK12M}] \
	-group [get_clocks {clk_sys}] \
	-group [get_clocks {clk_mem clk_cap clk_pin psram_clk_pin}]

# ---- SPI host interface ------------------------------------------------------
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {CONF_DATA0}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS2}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS3}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# ---- PSRAM ---------------------------------------------------------------------
# Writes: the chip samples SIO and CE# on the rising edge of PSRAM_CLK, half
# a period plus 1.54 ns after clk_mem launches them (tSP / tHD 2 ns, tCSP 2.5 / tCHD 3 ns)
set_output_delay -clock psram_clk_pin -max 2.0 [get_ports {PSRAM_SIO[*]}]
set_output_delay -clock psram_clk_pin -min -2.0 [get_ports {PSRAM_SIO[*]}]
set_output_delay -clock psram_clk_pin -max 2.5 [get_ports {PSRAM_CE}]
# tCHD (3 ns) is not checked: the hold is T/2 - 1.54 ns, under 3 ns above
# 104 MHz. psram-test runs at 108-133 MHz with T/4 (2.3-1.9 ns)
set_output_delay -clock psram_clk_pin -min -2.0 [get_ports {PSRAM_CE}]

# Reads: the capture point is swept at run time (eye scan)
set_false_path -from [get_ports {PSRAM_SIO[*]}]

# ---- Pins where timing is irrelevant -----------------------------------------
set_false_path -to [get_ports {VGA_*}]
set_false_path -to [get_ports {I2S_BCK}]
set_false_path -to [get_ports {I2S_LRCK}]
set_false_path -to [get_ports {I2S_DATA}]
set_false_path -to [get_ports {LED[*]}]
set_false_path -to [get_ports {SDRAM_*}]
set_false_path -from [get_ports {AUDIO_IN}]

# SIO output enables go on one clock before the data counts (ST_IDLE in
# psram_qpi.sv), except with CE# high for 1 clock after a read
set_multicycle_path -setup 2 -from [get_registers {*psram|sio_oe[*]}] -to [get_ports {PSRAM_SIO[*]}]
set_multicycle_path -hold 1 -from [get_registers {*psram|sio_oe[*]}] -to [get_ports {PSRAM_SIO[*]}]
