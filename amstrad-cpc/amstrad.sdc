#===============================================================================
# Amstrad CPC port - canonical timing constraints
# (adapted from common/template/machine.sdc)
#===============================================================================

set pll_base pll|altpll_component|auto_generated|pll1

# ---- Clocks -----------------------------------------------------------------

create_clock -name {CLK12M}  -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

# ---- Clock groups ------------------------------------------------------------

# SPI_SCK is asynchronous to the core PLL clocks.
set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks ${pll_base}|clk[*]]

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

# ---- Core-specific constraints ------------------------------------------------

# T80 just cannot run in 64 MHz, but it's safe to allow 2 clock cycles for the paths in it
set_multicycle_path -from {Amstrad_motherboard:motherboard|T80pa:CPU|T80:u0|*} -setup 2
set_multicycle_path -from {Amstrad_motherboard:motherboard|T80pa:CPU|T80:u0|*} -hold 1

set_multicycle_path -to {u765:u765|fdc.i_rpm_time[*][*][*]} -setup 4
set_multicycle_path -to {u765:u765|fdc.i_rpm_time[*][*][*]} -hold 3
