# Timing constraints of the SAM Coupe, from SAMCoupe_MiST/boards/sam.sdc

set pll_base pll|altpll_component|auto_generated|pll1

create_clock -name {CLK12M} -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

derive_pll_clocks

set clk_mem ${pll_base}|clk[0]
set clk_cap ${pll_base}|clk[1]
set clk_sys ${pll_base}|clk[2]

# SDRAM_CLK = clk_mem inverted by the DDIO register of the pin
create_generated_clock -name sdram_clk -source [get_pins $clk_mem] -invert [get_ports {SDRAM_CLK}]

# serial_packer gives a strobe for each MIDI byte, that is the clock of the serial FIFO of
# user_io: 15360 clocks apart or more
create_generated_clock -name {midi_strobe} -source [get_pins $clk_sys] -divide_by 1024 \
	[get_registers {serial_packer:midi_packer|serial_strobe_out}]

derive_clock_uncertainty

set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks [list $clk_mem $clk_cap $clk_sys sdram_clk midi_strobe]]

# SPI of the io controller
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI CONF_DATA0 SPI_SS2 SPI_SS3}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# SDRAM reads: the chip launches DQ on a rising edge of SDRAM_CLK (tAC 6 ns at CL 2, 6.4 with the
# board, tOH 2.5 ns); sdram_sam.sv takes it with clk_cap (clk_mem + 7.5 ns), on its first rising
# edge one period after the edge of the chip, and passes it to clk_mem on the next edge
set_input_delay -clock sdram_clk -max 6.4 [get_ports {SDRAM_DQ[*]}]
set_input_delay -clock sdram_clk -min 2.5 [get_ports {SDRAM_DQ[*]}]
set_multicycle_path -setup -end 2 -from [get_clocks sdram_clk] -to [get_clocks $clk_cap]
# Writes, address and commands: launched on clk_mem, taken by the chip half a period later
# (tIS 1.5 ns, tIH 0.8 ns)
set_output_delay -clock sdram_clk -max  1.5 [get_ports {SDRAM_DQ[*] SDRAM_A[*] SDRAM_BA[*] SDRAM_DQM* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock sdram_clk -min -0.8 [get_ports {SDRAM_DQ[*] SDRAM_A[*] SDRAM_BA[*] SDRAM_DQM* SDRAM_n* SDRAM_CKE}]

# The Z80 (T80pa) changes only with its enables, two clocks apart or more: two clocks inside
# it, and to the SDRAM controller, that waits for its read and write signals. The other
# registers look at its bus in every clock, so those paths have only one.
set cpu [get_registers {sam_core:sam_core|T80pa:cpu|*}]
set ram [get_registers {sam_core:sam_core|sdram:ram|*}]
set_multicycle_path -from $cpu -to $cpu -setup -end 2
set_multicycle_path -from $cpu -to $cpu -hold -end 1
set_multicycle_path -from $cpu -to $ram -setup -end 2
set_multicycle_path -from $cpu -to $ram -hold -end 1
# The pages: written by an OUT, some states before the next access to the memory
set pages [get_registers {sam_core:sam_core|lmpr[*] sam_core:sam_core|hmpr[*] sam_core:sam_core|ext_c[*] sam_core:sam_core|ext_d[*]}]
set_multicycle_path -from $pages -to $ram -setup -end 2
set_multicycle_path -from $pages -to $ram -hold -end 1

# The SAA1099 changes with ce_psg, one of each six clocks
set psg [get_registers {sam_core:sam_core|saa1099:psg|saa1099_output_mixer:*|*}]
set_multicycle_path -to $psg -setup -end 2
set_multicycle_path -to $psg -hold -end 1

# The options of the OSD only change by hand
set_false_path -from [get_registers {user_io:user_io|status[*]}]

# Pins where timing does not matter
set_false_path -to [get_ports {VGA_* LED[*]}]
set_false_path -to [get_ports {I2S_BCK I2S_LRCK I2S_DATA}]
set_false_path -from [get_ports {I2S_MIDI_*}]
