create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

set clk_sys   {pll|altpll_component|auto_generated|pll1|clk[0]}
set clk_mem {pll|altpll_component|auto_generated|pll1|clk[1]}
set clk_psram {pll|altpll_component|auto_generated|pll1|clk[2]}


# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks pll|altpll_component|auto_generated|pll1|clk[*]]

# PSRAM_CLK = clk_mem inverted, through an ALTDDIO_OUT (common/psram/psram.sv)
create_generated_clock -name psram_clk -source [get_pins $clk_mem] -invert [get_ports PSRAM_CLK]
# the chip samples SIO and CE# on the rising edge of PSRAM_CLK (tSP, tHD 2 ns)
set_output_delay -clock psram_clk -max  2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
set_output_delay -clock psram_clk -min -2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
# reads: fixed capture checked on the board (common/psram/readme.md)
set_false_path -from [get_ports {PSRAM_SIO[*]}]

# status/buttons cross from clk_sys (36MHz) to clk_mem (133MHz) as quasi-static signals
set_false_path -from [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[1]}]

# Group all MCU-to-FPGA SPI configuration and data input lines
set mist_async_inputs [get_ports {CONF_DATA0 SPI_DI SPI_DO SPI_SS2 SPI_SS3 SPI_SS4}]

# Instruct TimeQuest to ignore synchronous setup/hold checking on these paths^M
set_false_path -from $mist_async_inputs

# Group all non-critical peripheral output lines
set peripheral_async_outputs [get_ports {I2S_BCK I2S_DATA I2S_LRCK SPI_DO}]

# Instruct TimeQuest to bypass synchronous clock path evaluations for these ports
set_false_path -to $peripheral_async_outputs


