set pll_base pll|altpll_component|auto_generated|pll1

create_clock -name {CLK12M} -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

set clk_ram [get_clocks ${pll_base}|clk\[0\]]
set sdram_clk [get_clocks ${pll_base}|clk\[1\]]
set clk_sys [get_clocks ${pll_base}|clk\[2\]]

set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks [list ${pll_base}|clk\[0\] ${pll_base}|clk\[1\] ${pll_base}|clk\[2\]]]

# SPI of the io controller, as in common/template/machine.sdc
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI CONF_DATA0 SPI_SS2 SPI_SS3}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# SDRAM. SDRAM_CLK is 2 ns earlier than clk_ram, the clock of the controller. The data is
# taken at the second edge of clk_ram after the one of SDRAM_CLK
set_input_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]
set_multicycle_path -from $sdram_clk -to $clk_ram -setup -end 2
set_output_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock $sdram_clk -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# The requests of the core are taken two clocks after they change, and what is read is
# used eight clocks later at least
set core [get_registers {lynx:lynx|*}]
set ram [get_registers {lynx_ram:lynx_ram|*}]
set_multicycle_path -from $core -to $ram -setup -end 2
set_multicycle_path -from $core -to $ram -hold -end 1
set ram_data [get_registers {lynx_ram:lynx_ram|cpu_dout[*] lynx_ram:lynx_ram|video_dout[*]}]
set_multicycle_path -from $ram_data -to $clk_sys -setup -start 3
set_multicycle_path -from $ram_data -to $clk_sys -hold -start 2

set_false_path -from [get_ports {AUDIO_IN}]
set_false_path -to [get_ports {SDRAM_CLK VGA_* LED[*] I2S_*}]
