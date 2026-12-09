# CoCo3 timing constraints, from common/template/machine.sdc.
# PLL: clk[0] CLK_114 (SDRAM controller), clk[1] CLK_57 (clk_sys), clk[2] CLK_28,
# clk[3] CLK_14, clk[4] SDRAM_CLK (2 ns ahead of CLK_114). The SDRAM pins are
# referenced to clk[4], which drives SDRAM_CLK.

set pll_base pll|altpll_component|auto_generated|pll1

# ---- Clocks -----------------------------------------------------------------

create_clock -name {CLK12M}  -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK} -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]

# Optional 50 MHz reference (only used by some ports, see header note 2).
if {[llength [get_ports {CLOCK_50}]]} {
	create_clock -name {CLOCK_50} -period 20.000 [get_ports {CLOCK_50}]
}

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

# ---- Clock groups ------------------------------------------------------------

# SPI_SCK and CLOCK_50 are asynchronous to the core PLL clocks.
set_clock_groups -asynchronous \
	-group [get_clocks {SPI_SCK}] \
	-group [get_clocks ${pll_base}|clk[*]]

if {[llength [get_ports {CLOCK_50}]]} {
	set_clock_groups -asynchronous \
		-group [get_clocks {CLOCK_50}] \
		-group [get_clocks ${pll_base}|clk[*]]
}

# ---- SPI host interface ------------------------------------------------------
# The host MCU drives the SPI inputs on the falling edge of SPI_SCK and the
# FPGA samples them on the rising edge; the FPGA drives SPI_DO on the falling
# edge. user_io.v / data_io.v clock all SPI registers from spi_sck.
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DI}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {CONF_DATA0}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS2}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS3}]
set_input_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_SS4}]
set_output_delay -add_delay -clock_fall -clock [get_clocks {SPI_SCK}] 1.000 [get_ports {SPI_DO}]

# ---- SDRAM -------------------------------------------------------------------
# Read side (SDRAM_DQ driven by the SDRAM, sampled on clk[0]).
set_input_delay -clock [get_clocks ${pll_base}|clk[4]] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks ${pll_base}|clk[4]] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

# Write side. -max 1.5 models the SDRAM access time; -min 1.0 models the SDRAM
# hold time (tDH ~1ns). NOTE on polarity: a MORE negative -min TIGHTENS hold
# (the -min delay is subtracted from the data required time), so relaxing hold
# means making -min MORE positive. -0.8 failed on ports generating SDRAM_CLK in
# fabric (`assign SDRAM_CLK = clk_sys`); 1.0 passes on all corners.
set_output_delay -clock [get_clocks ${pll_base}|clk[4]] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks ${pll_base}|clk[4]] -reference_pin [get_ports {SDRAM_CLK}] -min 1.0 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

set_false_path -to [get_ports {SDRAM_CLK}]

# ---- Pins where timing is irrelevant -----------------------------------------
# VGA: the signals only need to arrive together, delay is not important.
set_false_path -to [get_ports {VGA_*}]

# I2S audio DAC: BCLK/LRCK/DATA are clocked by the DAC itself; the signals only
# need to be coherent, no external setup/hold requirement to enforce.
set_false_path -to [get_ports {I2S_BCK}]
set_false_path -to [get_ports {I2S_LRCK}]
set_false_path -to [get_ports {I2S_DATA}]

# LEDs and slow MCU control outputs.
set_false_path -to [get_ports {LED[*]}]
set_false_path -to [get_ports {MCU_MOTOR_OUT}]

# Sigma-delta DACs / analog audio outputs.
set_false_path -to [get_ports {AUDIO_L}]
set_false_path -to [get_ports {AUDIO_R}]

# ---- Asynchronous inputs ------------------------------------------------------
# Tape/audio and UART inputs are asynchronous to the core clocks; they are
# sampled through synchronizer chains.
set_false_path -from [get_ports {AUDIO_IN}]
set_false_path -from [get_ports {MCU_AUDIO_IN}]
set_false_path -from [get_ports {UART_RX}]

# ---- Core-specific constraints (multicycle paths, etc.) go here --------------

# The 6809 steps on cpu_e, three clk_sys cycles after cpu_cycle_ena latched its data
# input (cpu_d). VMA is taken on the step, the bus outputs three cycles after it, and
# no bus cycle (so no new cpu_cycle_ena) starts before that, so steps are at least six
# cycles apart (see rtl/coco3fpga.sv).
set cpu_regs [get_registers {coco3fpga:coco3|mc6809x:GLBCPU09|*}]
set cpu_d    [get_registers {coco3fpga:coco3|cpu_d[*]}]
set cpu_bus  [get_registers {coco3fpga:coco3|cpu_addr_r[*] coco3fpga:coco3|cpu_dout_r[*] coco3fpga:coco3|cpu_rw_r coco3fpga:coco3|VMA}]
set_multicycle_path -setup -end 3 -from $cpu_regs -to $cpu_bus
set_multicycle_path -hold  -end 2 -from $cpu_regs -to $cpu_bus
set_multicycle_path -setup -end 3 -from $cpu_regs -to $cpu_regs
set_multicycle_path -hold  -end 2 -from $cpu_regs -to $cpu_regs
set_multicycle_path -setup -end 3 -from $cpu_d -to $cpu_regs
set_multicycle_path -hold  -end 2 -from $cpu_d -to $cpu_regs

# CPU reads: DATA_IN is captured into cpu_d at the end of the bus cycle (the edge where
# read side effects happen too). Its sources change on CPU writes, at least a bus cycle
# earlier, or rarely (RTC, interrupt flags); only the SDRAM read data (hold_data_L,
# sdram_BE_*), set one cycle before the capture, needs a single cycle.
set cpu_d_fast [get_registers {coco3fpga:coco3|hold_data_L[*] coco3fpga:coco3|sdram_BE_0 coco3fpga:coco3|sdram_BE_1}]
set cpu_d_src  [remove_from_collection [get_registers {coco3fpga:coco3|*}] $cpu_d_fast]
set_multicycle_path -setup -end 2 -from $cpu_d_src -to $cpu_d
set_multicycle_path -hold  -end 1 -from $cpu_d_src -to $cpu_d

# CPU address and MMU state are stable at least a clk_sys cycle before a CPU SDRAM
# request (clk_sys falling edge -> CLK_114).
set sdram_addr_src [get_registers {coco3fpga:coco3|cpu_addr_r[*] coco3fpga:coco3|cpu_rw_r coco3fpga:coco3|cpu_dout_r[*] coco3fpga:coco3|MMU_EN coco3fpga:coco3|MMU_TR coco3fpga:coco3|VEC_PAG_RAM coco3fpga:coco3|SAM*}]
set_multicycle_path -setup -end 2 -from $sdram_addr_src -to [get_registers {sdram_32r8w:sdram|*}]
set_multicycle_path -hold  -end 1 -from $sdram_addr_src -to [get_registers {sdram_32r8w:sdram|*}]

# The video fetch (CLK_114) starts a line on HBORDER rising; the row address and the
# video mode registers (clk_sys falling edge) change a horizontal blank earlier or on
# CPU writes.
set vid_addr_src [get_registers {coco3fpga:coco3|COCO3VIDEO:MISTER_COCOVID|* coco3fpga:coco3|COCO1 coco3fpga:coco3|V[*] coco3fpga:coco3|GRMODE coco3fpga:coco3|VERT[*] coco3fpga:coco3|VDG_CONTROL[*] coco3fpga:coco3|LPF[*] coco3fpga:coco3|VERT_FIN_SCRL[*] coco3fpga:coco3|HLPR coco3fpga:coco3|LPR[*] coco3fpga:coco3|HRES[*] coco3fpga:coco3|CRES[*] coco3fpga:coco3|HVEN coco3fpga:coco3|SCRN_START_*[*] coco3fpga:coco3|ROM[*] coco3fpga:coco3|HOR_OFFSET[*]}]
set_multicycle_path -setup -end 2 -from $vid_addr_src -to [get_registers {sdram_32r8w:sdram|* coco3fpga:coco3|coco_mem_fetch:video_fetch|*}]
set_multicycle_path -hold  -end 1 -from $vid_addr_src -to [get_registers {sdram_32r8w:sdram|* coco3fpga:coco3|coco_mem_fetch:video_fetch|*}]

# The video generator latches a pixel colour every fourth clk_sys cycle (PIX_CLK).
set_multicycle_path -setup -end 4 -to [get_registers {coco3fpga:coco3|COCO3VIDEO:MISTER_COCOVID|COLOR[*]}]
set_multicycle_path -hold  -end 3 -to [get_registers {coco3fpga:coco3|COCO3VIDEO:MISTER_COCOVID|COLOR[*]}]

# OSD options are static.
set_false_path -from [get_registers {user_io:user_io|status[*]}]

# SDRAM read data: the controller takes word 0 from the pins at the fourth CLK_114 edge
# after READ (checked on the board: a cycle later reads word 1). The datasheet tAC and
# the input delays above put it later, so this relationship is a model, not a check.
set_multicycle_path -setup -end 2 -from [get_clocks ${pll_base}|clk[4]] -to [get_clocks ${pll_base}|clk[0]]
set_multicycle_path -hold  -end 1 -from [get_clocks ${pll_base}|clk[4]] -to [get_clocks ${pll_base}|clk[0]]
