set pll_base pll|altpll_component|auto_generated|pll1

create_clock -name {CLK12M} -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

set clk100 [get_clocks ${pll_base}|clk\[0\]]
set sdram_clk [get_clocks ${pll_base}|clk\[1\]]
set clk50 [get_clocks ${pll_base}|clk\[2\]]
set clk25 [get_clocks ${pll_base}|clk\[3\]]

set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks [list ${pll_base}|clk\[0\] ${pll_base}|clk\[1\] ${pll_base}|clk\[2\] ${pll_base}|clk\[3\]]]

# SPI of the io controller, as in common/template/machine.sdc
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI CONF_DATA0 SPI_SS2 SPI_SS3}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# SDRAM. SDRAM_CLK is 2 ns earlier than clk100, the clock of the controller. The data is
# taken at the second edge of clk100 after the one of SDRAM_CLK
set_input_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]
set_multicycle_path -from $sdram_clk -to $clk100 -setup -end 2
set_output_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# The CPU changes at pos 9 of the frame of the SDRAM, its address is taken at pos 0 (3
# clocks) and the data is there from pos 6 (3 clocks)
set cpu [get_registers {*|p65c816_wrap:cpu|*}]
set sdram [get_registers {*|sdram_x16:sdram|*}]
set_multicycle_path -from $cpu -to $sdram -setup -end 3
set_multicycle_path -from $cpu -to $sdram -hold -end 2
set_multicycle_path -from [get_registers {*|sdram_x16:sdram|m_dout[*]}] -to $clk25 -setup -start 3
set_multicycle_path -from [get_registers {*|sdram_x16:sdram|m_dout[*]}] -to $clk25 -hold -start 2

# The CPU only changes in one of each three edges of clk25
set_multicycle_path -from $cpu -to $cpu -setup 3
set_multicycle_path -from $cpu -to $cpu -hold 2

# The banks and the byte of the ROM file also change at pos 9
set banks [get_registers {*|ram_bank[*] *|rom_bank[*] *|ld_on *|ld_addr[*] *|ld_data[*] *|cpu_reset}]
set_multicycle_path -from $banks -to $sdram -setup -end 3
set_multicycle_path -from $banks -to $sdram -hold -end 2

set_false_path -to [get_ports {SDRAM_CLK VGA_* LED[*] I2S_*}]
