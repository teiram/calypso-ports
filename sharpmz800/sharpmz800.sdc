create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks {pll|altpll_component|auto_generated|pll1|clk[*]}] \
    -group [get_clocks {pll_video|altpll_component|auto_generated|pll1|clk[*]}]

# SDRAM_CLK is clk[2], 2 ns earlier than clk[1], the clock of the controller
set sdram_clk pll|altpll_component|auto_generated|pll1|clk[2]

set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

# The data is taken at the second edge of clk[1] after the one of SDRAM_CLK
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[1]}] -setup -end 2

# The machine takes the data when the controller has it in a register, never from the pins
set_false_path -from [get_ports SDRAM_DQ[*]] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}]

set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

set_false_path -to [get_ports {SDRAM_CLK}]
