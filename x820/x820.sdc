create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 [get_ports {SPI_SCK}]

derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

set pll_base pll|altpll_component|auto_generated|pll1

# SDRAM_CLK is clk[0] inverted by the DDIO register of the pin
create_generated_clock -name sdram_clk -source [get_pins ${pll_base}|clk\[0\]] -invert [get_ports {SDRAM_CLK}]

set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks [list ${pll_base}|clk\[0\] sdram_clk]] \
    -group [get_clocks ${pll_base}|clk\[1\]]

# The data is taken on the falling edge of clk[0] after the edge of SDRAM_CLK that launches it
set_input_delay -clock sdram_clk -max 6.4 [get_ports {SDRAM_DQ[*]}]
set_input_delay -clock sdram_clk -min 2.7 [get_ports {SDRAM_DQ[*]}]

set_output_delay -clock sdram_clk -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock sdram_clk -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

set_false_path -to [get_ports {VGA_* LED[*] I2S_*}]
