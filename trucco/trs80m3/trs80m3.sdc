create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# CPU (2 MHz) and video (10 MHz) clocks, divided in trs80.vhd
set sys_clk {pll|altpll_component|auto_generated|pll1|clk[0]}
create_generated_clock -name cpu_clk -source [get_pins $sys_clk] -divide_by 10 [get_registers {trs80:trs80|clock_cpu_s}]
create_generated_clock -name video_clk -source [get_pins $sys_clk] -divide_by 2 [get_registers {trs80:trs80|clock_video_s}]

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks {pll|altpll_component|auto_generated|pll1|clk[*] cpu_clk video_clk}]

set sdram_clk {pll|altpll_component|auto_generated|pll1|clk[1]}

# SDRAM delays
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# The memories and registers answer the CPU in a few clocks, and it takes the data much later
set_multicycle_path -start -setup -from [get_clocks $sys_clk] -to [get_clocks cpu_clk] 2
set_multicycle_path -start -hold -from [get_clocks $sys_clk] -to [get_clocks cpu_clk] 1
set_multicycle_path -start -setup -from [get_clocks $sdram_clk] -to [get_clocks cpu_clk] 2
set_multicycle_path -start -hold -from [get_clocks $sdram_clk] -to [get_clocks cpu_clk] 1
