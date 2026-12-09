# Calypso CYC1000 timing constraints for the Game & Watch port, from common/template/machine.sdc.
# clk[0] system 85.2 MHz, clk[1] video 28.4 MHz, clk[2] SDRAM_CLK (clk[0] 2.5 ns early).

set pll_base pll|altpll_component|auto_generated|pll1
set clk_sys ${pll_base}|clk[0]
set clk_vid ${pll_base}|clk[1]
set clk_sdram ${pll_base}|clk[2]

# ---- Clocks -----------------------------------------------------------------

create_clock -name {CLK12M} -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

# ---- Clock groups ------------------------------------------------------------

# the video clock meets the system clock only in dual clock RAMs and synchronised toggles
set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks [list $clk_sys $clk_sdram]] \
	-group [get_clocks $clk_vid]

# ---- SPI host interface ------------------------------------------------------
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {CONF_DATA0}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS2}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS3}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS4}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# ---- SDRAM -------------------------------------------------------------------
# Constrained against the SDRAM clock (as the QBert port at 100 MHz): read data are
# captured RD_LAT = CL + 1 system clocks after the READ command (see rtl/gnw_sdram.sv).
set_input_delay -clock [get_clocks $clk_sdram] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $clk_sdram] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]
set_output_delay -clock [get_clocks $clk_sdram] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $clk_sdram] -reference_pin [get_ports {SDRAM_CLK}] -min 1.0 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_multicycle_path -setup -end 2 -from [get_clocks $clk_sdram] -to [get_clocks $clk_sys]
set_multicycle_path -hold -end 1 -from [get_clocks $clk_sdram] -to [get_clocks $clk_sys]

set_false_path -to [get_ports {SDRAM_CLK}]

# ---- Pins where timing is irrelevant -----------------------------------------
set_false_path -to [get_ports {VGA_*}]
set_false_path -to [get_ports {I2S_BCK}]
set_false_path -to [get_ports {I2S_LRCK}]
set_false_path -to [get_ports {I2S_DATA}]
set_false_path -to [get_ports {LED[*]}]
set_false_path -from [get_ports {AUDIO_IN}]
