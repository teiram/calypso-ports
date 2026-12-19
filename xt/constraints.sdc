set pll_base pll|altpll_component|auto_generated|pll1
set pllv_base pllvideo|altpll_component|auto_generated|pll1

# ---- Clocks -----------------------------------------------------------------

create_clock -name {CLK12M}  -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

derive_pll_clocks -create_base_clocks

# Clocks made from logic, only used to derive the CPU, peripheral and UART clock enables
create_generated_clock -name clk_14_318 -source [get_pins ${pllv_base}|clk[0]] -divide_by 2 [get_registers {clk_14_318}]
create_generated_clock -name clk_uart2 -source [get_pins ${pll_base}|clk[1]] -divide_by 64 [get_registers {clk_uart2_en}]
create_generated_clock -name clk_4_77 -source [get_registers {clk_14_318}] -divide_by 3 -duty_cycle 33 [get_registers {clk_div3:clk_normal|clk_out}]

derive_clock_uncertainty

# ---- Clock groups ------------------------------------------------------------
# clk[0] is the CPU core (100 MHz), clk[1] the chipset (50 MHz), clk[2] the SDRAM and
# clk[3] the UART. The other domains go through synchronisers.
set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks [list ${pll_base}|clk\[0\] ${pll_base}|clk\[1\] ${pll_base}|clk\[2\]]] \
    -group [get_clocks ${pll_base}|clk\[3\]] \
    -group [get_clocks [list ${pllv_base}|clk\[0\] ${pllv_base}|clk\[1\]]] \
    -group [get_clocks {clk_14_318 clk_4_77}] \
    -group [get_clocks {clk_uart2}]

# ---- SPI host interface ------------------------------------------------------

set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI CONF_DATA0 SPI_SS2 SPI_SS3 SPI_SS4}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# ---- SDRAM -------------------------------------------------------------------
# SDRAM_CLK is clk[2], 2 ns earlier than clk[1], the clock of the controller.
set sdram_clk ${pll_base}|clk\[2\]
set sdram_out [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports {SDRAM_DQ[*]}]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports {SDRAM_DQ[*]}]
# The data is taken at the second edge of clk[1] after the one of SDRAM_CLK. RAM.sv also
# passes it to the CPU core (clk[0]) in that cycle, it has to be there at the same edge.
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks ${pll_base}|clk\[1\]] -setup -end 2
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks ${pll_base}|clk\[0\]] -setup -end 3
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks ${pll_base}|clk\[0\]] -hold -end 2

set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 $sdram_out
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 $sdram_out

set_false_path -to [get_ports {SDRAM_CLK}]

# ---- Pins where timing is irrelevant -----------------------------------------

set_false_path -to [get_ports {VGA_* LED[*] I2S_*}]
set_false_path -from [get_ports {AUDIO_IN}]
