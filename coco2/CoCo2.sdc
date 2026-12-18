# Clock constraints

create_clock -name {CLK12M} -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

# Clock groups
set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks {pll|altpll_component|auto_generated|pll1|clk[*]}]

set sys_clk   {pll|altpll_component|auto_generated|pll1|clk[0]}
set sdram_clk {pll|altpll_component|auto_generated|pll1|clk[1]}

# SDRAM delays
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# SDRAM_CLK is 2 ns earlier than clk57: the read data is taken at the second edge after it
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks $sys_clk] -setup -end 2

# The 6809 registers change at the enables of the falling edges of E and Q, 8 clocks apart
# at least, at the same time as E goes low, so nothing takes their outputs in the next clock
set_multicycle_path -from [get_registers {*|mc6809is:cpu|*}] -setup 2
set_multicycle_path -from [get_registers {*|mc6809is:cpu|*}] -hold 1
# The registers of the SAM and the PIAs, the rows of the keyboard and the FDC data change with clk_enable,
# 4 clocks before the 6809 can take them
foreach r {mc6883:sam|* pia6520:pia|* pia6520:pia1|* kb_rows_r[*] fdc_dout_r[*]} {
	set_multicycle_path -from [get_registers "*|$r"] -to [get_registers {*|mc6809is:cpu|*}] -setup 2
	set_multicycle_path -from [get_registers "*|$r"] -to [get_registers {*|mc6809is:cpu|*}] -hold 1
}
# Changing these options, Dragon and 64 KB, resets the computer
foreach b {9 10} {
	set_multicycle_path -from [get_registers "user_io:user_io|status\[$b\]"] -to [get_registers {*|mc6809is:cpu|*}] -setup 2
	set_multicycle_path -from [get_registers "user_io:user_io|status\[$b\]"] -to [get_registers {*|mc6809is:cpu|*}] -hold 1
}
# The drive register is written while E is high, long before the 6809 takes its inputs
set_multicycle_path -from [get_registers {*|fdc_drive_sel[*]}] -to [get_registers {*|mc6809is:cpu|*}] -setup 2
set_multicycle_path -from [get_registers {*|fdc_drive_sel[*]}] -to [get_registers {*|mc6809is:cpu|*}] -hold 1

# False paths
set_false_path -to [get_ports {VGA_*}]
set_false_path -to [get_ports {SDRAM_CLK}]
set_false_path -to [get_ports {LED[0]}]
