# SNES for Calypso, SNESTang-style memory (snes_calypso.sv)

create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 40.000 [get_ports {SPI_SCK}]

derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

set sdram_clk "pll|altpll_component|auto_generated|pll1|clk[0]"
set mem_clk   "pll|altpll_component|auto_generated|pll1|clk[1]"
set sys_clk   "pll|altpll_component|auto_generated|pll1|clk[2]"
set psram_clk "pll|altpll_component|auto_generated|pll1|clk[3]"

set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks pll|altpll_component|auto_generated|pll1|clk[*]]

# VGA
set_output_delay -clock [get_clocks $sys_clk] -max 0 [get_ports {VGA_*}]
set_output_delay -clock [get_clocks $sys_clk] -min -5 [get_ports {VGA_*}]
set_multicycle_path -to {VGA_*[*]} -setup 2
set_multicycle_path -to {VGA_*[*]} -hold 1

# SDRAM (W9864G6, CL2 at 86 MHz)
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.5 [get_ports SDRAM_DQ[*]]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# SDRAM_CLK leads clk_mem by 90 degrees: the read data is taken one clk_mem
# edge later than the analyzer assumes
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks $mem_clk] -setup -end 2

# controller -> core (clk_mem = 4 x clk_sys): the port data is written when
# an access ends and read by the core in a later clk_sys cycle
set_multicycle_path -from [get_clocks $mem_clk] -to [get_clocks $sys_clk] -setup -start 3
set_multicycle_path -from [get_clocks $mem_clk] -to [get_clocks $sys_clk] -hold -start 2

# PSRAM (powerpack, optional), fixed timing as in psram-test, at 86.4 MHz. PSRAM_CLK is
# clk[4] (clk_psram -90 degrees) through an ALTDDIO_OUT; the controller
# drives SIO/CE# from the rising edge of clk_psram and captures the read data
# on its falling edge (I/O cell).
create_generated_clock -name psram_clk_pin -source [get_pins -compatibility_mode {*pll1|clk[4]}] [get_ports {PSRAM_CLK}]
# writes: chip setup/hold 2 ns (tSP/tHD, APS6404L)
set_output_delay -clock psram_clk_pin -max  2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
set_output_delay -clock psram_clk_pin -min -2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
# reads: the chip drives each nibble after the falling edge of PSRAM_CLK
# (clock to data max 5 ns at 85C + board, data hold 1.5 ns)
set_input_delay -clock psram_clk_pin -clock_fall -max 5.5 [get_ports {PSRAM_SIO[*]}]
set_input_delay -clock psram_clk_pin -clock_fall -min 1.5 [get_ports {PSRAM_SIO[*]}]
# a nibble is captured at the second falling edge of clk_psram after the
# PSRAM_CLK falling edge that launched it. Hold stays at the default edge:
# the next nibble must not arrive before that capture
set_multicycle_path -setup 2 -from [get_clocks psram_clk_pin] -to [get_clocks $psram_clk]
# controller -> bus (clk_sys = clk_psram / 4): the falling edges of clk_sys
# coincide with rising edges of clk_psram; the requirement is one clk_psram
# period
set_max_delay -from [get_registers {psram_ctrl:psram|*}] -to [get_clocks $sys_clk] 11.0
set_min_delay -from [get_registers {psram_ctrl:psram|*}] -to [get_clocks $sys_clk] 0.0

set_false_path -to [get_ports {SDRAM_CLK}]
set_false_path -to [get_ports {LED[*]}]

