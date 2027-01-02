# From boards/sage2.sdc of the original core

set pll_base pll|altpll_component|auto_generated|pll1

create_clock -name {CLK12M} -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

derive_pll_clocks

set clk_sys ${pll_base}|clk[0]
set clk_cap ${pll_base}|clk[1]
set clk_pix ${pll_base}|clk[2]

# SDRAM_CLK = clk_sys inverted by the DDIO register of the pin
create_generated_clock -name sdram_clk -source [get_pins $clk_sys] -invert [get_ports {SDRAM_CLK}]
set pll_group [list $clk_sys $clk_cap $clk_pix sdram_clk]

derive_clock_uncertainty

set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks $pll_group]

# SPI of the io controller
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI CONF_DATA0 SPI_SS2 SPI_SS3}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# SDRAM reads: the chip launches DQ on a rising edge of SDRAM_CLK (tAC 6 ns at CL 2, tOH
# 2.5 ns); rtl/sdram_sage.sv takes it with clk_cap (clk_sys + 7.5 ns), on its first rising
# edge one period after the edge of the chip, and passes it to clk_sys on the next edge
set_input_delay -clock sdram_clk -max 6.0 [get_ports {SDRAM_DQ[*]}]
set_input_delay -clock sdram_clk -min 2.5 [get_ports {SDRAM_DQ[*]}]
set_multicycle_path -setup -end 2 -from [get_clocks sdram_clk] -to [get_clocks $clk_cap]
# Writes, address and commands: launched on clk_sys, taken by the chip half a period later
# (tIS 1.5 ns, tIH 0.8 ns)
set_output_delay -clock sdram_clk -max  1.5 [get_ports {SDRAM_DQ[*] SDRAM_A[*] SDRAM_BA[*] SDRAM_DQM* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock sdram_clk -min -0.8 [get_ports {SDRAM_DQ[*] SDRAM_A[*] SDRAM_BA[*] SDRAM_DQM* SDRAM_n* SDRAM_CKE}]

# The 68000 changes only with its enables, that are three clocks apart or more (sage2.sv).
# Its address and data are taken after the control lines, which go through act_* and
# cpu_dtack: only the paths to those registers, and to the ones that stop it, have one clock.
set cpu  [get_registers {sage2:sage2|fx68k:cpu|*}]
set once [get_registers {sage2:sage2|act_* sage2:sage2|cpu_dtack sage2:sage2|cpu_berr sage2:sage2|silence[*] sage2:sage2|io_reset}]
set rest [remove_from_collection [get_registers {*}] $once]
set_multicycle_path -from $cpu -to $rest -setup -end 2
set_multicycle_path -from $cpu -to $rest -hold -end 1

# The picture has another clock of the same PLL (25.2 MHz). Only these registers see the ones of the terminal: the cursor and the
# options, that change slowly. The cells go through the memory, that has the two clocks
set_false_path -from [get_clocks $clk_sys] -to [get_registers {*sage_video:*|c_row[0][*] *sage_video:*|c_col[0][*] *sage_video:*|c_how[0][*] *sage_video:*|tv_s[0]}]

# Pins where timing does not matter
set_false_path -to [get_ports {VGA_* LED[*] I2S_*}]

# The options of the OSD only change by hand
set_false_path -from [get_registers {user_io_sd:user_io|status[*]}]
