set pll_base pll|altpll_component|auto_generated|pll1

create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# The strobe of the messages of the drive is a clock in user_io
create_generated_clock -name {iec_strobe} -source [get_pins ${pll_base}|clk\[1\]] -divide_by 2 [get_registers {iec_device:iec_device|tx_strobe}]

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks [list ${pll_base}|clk\[0\] ${pll_base}|clk\[1\] ${pll_base}|clk\[2\] iec_strobe]]

# SDRAM. SDRAM_CLK is clk[2], 2 ns earlier than clk[0], the clock of the controller
set clk64 [get_clocks ${pll_base}|clk\[0\]]
set clk_sys [get_clocks ${pll_base}|clk\[1\]]
set sdram_clk [get_clocks ${pll_base}|clk\[2\]]

set_input_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

# The read data is taken at the second edge of clk[0] after the one of SDRAM_CLK
set_multicycle_path -from $sdram_clk -to $clk64 -setup -end 2

set_output_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# The controller takes its inputs only at the edges of clk[0] that are also of clk[1],
# except sys_toggle, that tells it which ones they are
set sdram_inputs [get_registers {sdram:sdram|sd_* sdram:sdram|last_* sdram:sdram|q[*] sdram:sdram|*caddr* sdram:sdram|bt*}]
set_multicycle_path -from $clk_sys -to $sdram_inputs -setup -end 2
set_multicycle_path -from $clk_sys -to $sdram_inputs -hold -end 1

# Vertical sync of the VDC: the registers are still while the sync is calculated
set_multicycle_path -from [get_registers {*|vdc_top:vdc|reg_*}] -to [get_registers {*|vdc_signals_v:signals_v|vs*}] -setup 4
set_multicycle_path -from [get_registers {*|vdc_top:vdc|reg_*}] -to [get_registers {*|vdc_signals_v:signals_v|vs*}] -hold 3
