create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set pll_base pll|altpll_component|auto_generated|pll1
set sdram_clk ${pll_base}|clk\[0\]
set mem_clk   ${pll_base}|clk\[1\]
set clk_28    ${pll_base}|clk\[2\]
set clk_14    ${pll_base}|clk\[3\]
set clk_7     ${pll_base}|clk\[4\]

# 3.5 MHz with contention
create_generated_clock -name clk_3m5 -source [get_pins $clk_7] -divide_by 2 [get_registers clk_3m5_cont]

# The clock of the CPU is one of these, never two at the same time
create_generated_clock -name cpu_3m5 -source [get_registers clk_3m5_cont] [get_pins {clocks|gated_clks[0]|combout}]
create_generated_clock -name cpu_7   -source [get_pins $clk_7]  [get_pins {clocks|gated_clks[1]|combout}]
create_generated_clock -name cpu_14  -source [get_pins $clk_14] [get_pins {clocks|gated_clks[2]|combout}]
create_generated_clock -name cpu_28  -source [get_pins $clk_28] [get_pins {clocks|gated_clks[3]|combout}]

set_clock_groups -logically_exclusive \
    -group [get_clocks {cpu_3m5}] -group [get_clocks {cpu_7}] \
    -group [get_clocks {cpu_14}] -group [get_clocks {cpu_28}]

set_clock_groups -asynchronous \
    -group [get_clocks {SPI_SCK}] \
    -group [get_clocks [list $sdram_clk $mem_clk $clk_28 $clk_14 $clk_7 clk_3m5 cpu_3m5 cpu_7 cpu_14 cpu_28]]

# SDRAM. SDRAM_CLK is 2.2 ns earlier than the clock of the controller, that takes the
# read data at the second edge
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]
set_multicycle_path -from [get_clocks $sdram_clk] -to [get_clocks $mem_clk] -setup -end 2

set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks $sdram_clk] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# From here like in the MiST version of the core (ZXN_MiST/ZXN.sdc)
# Synchronizers of the change of speed
set_false_path -to [get_registers {clock_mux:clocks|ena_r0[*]}]

# The wait signals are only used with the CPU at 14 and 28 MHz
set_false_path -from [get_registers {sdram:sdram|cpuwait sdram:sdram|cpuwait2}] -to [get_clocks {cpu_3m5 cpu_7}]

# The address and the data of the CPU are ready before the request
foreach clk [list $clk_28 $clk_14 $clk_7 cpu_28 cpu_14 cpu_7] {
    set_multicycle_path -from [get_clocks $clk] -to [get_clocks $mem_clk] -setup 2
    set_multicycle_path -from [get_clocks $clk] -to [get_clocks $mem_clk] -hold 1
}
foreach clk {clk_3m5 cpu_3m5} {
    set_multicycle_path -from [get_clocks $clk] -to [get_clocks $mem_clk] -setup 3
    set_multicycle_path -from [get_clocks $clk] -to [get_clocks $mem_clk] -hold 2
    set_multicycle_path -from [get_clocks $clk] -to [get_clocks $clk_28] -setup 2
    set_multicycle_path -from [get_clocks $clk] -to [get_clocks $clk_28] -hold 1
}

# The Z80 takes the data in the middle of T3. Its registers, except TState, change before T2,
# or after it only in an opcode fetch, when that byte is not used. The speed changes between
# bus cycles and the interrupt decoder in T4
set z80 [remove_from_collection \
    [get_registers {*|T80Na:cpu_mod|*}] \
    [get_registers {*|T80Na:cpu_mod|DI_Reg[*] *|T80N:z80n|TState[*]}]]
set between_cycles [get_registers {*:zxnext_instance|cpu_speed[*] *:zxnext_instance|expbus_eff_* *|im2_control:im2ctl_mod|state.*}]
set z80_data [get_registers {*|T80Na:cpu_mod|DI_Reg[*]}]
set dma_data [get_registers {*|z80dma:dma_mod|dma_d_n_s[*] *|z80dma:dma_mod|dma_d_p_s[*]}]
foreach regs [list $z80 $between_cycles] {
    set_multicycle_path -from $regs -to $z80_data -setup 2
    set_multicycle_path -from $regs -to $z80_data -hold 1
    # The DMA takes the data with the Z80 stopped
    set_multicycle_path -from $regs -to $dma_data -setup 2
    set_multicycle_path -from $regs -to $dma_data -hold 1
}

# These change in the middle of T1, or after T2, and the opcode is taken at the end of T2,
# by the Z80 and by the interrupt decoder
set opcode [get_registers {*|T80N:z80n|IR[*] *|im2_control:im2ctl_mod|cpu_opcode[*]}]
set z80_strobes [get_registers {*|T80Na:cpu_mod|IORQ_t1 *|T80Na:cpu_mod|MREQ *|T80Na:cpu_mod|RD}]
set_multicycle_path -from $z80_strobes -to $opcode -setup 2
set_multicycle_path -from $z80_strobes -to $opcode -hold 1

# The Z80 does not see the DMA when it has the bus. The DMA has its address from the start
# of a read, with 2 cycles at least, and takes the data in the middle of the last one. Its
# states only change the signals at 14 MHz
set_false_path -from [get_registers {*|z80dma:dma_mod|*}] -to $z80_data
set_false_path -from [get_registers {*|z80dma:dma_mod|*}] -to $opcode
set dma_start [get_registers {*|z80dma:dma_mod|dma_a_s[*] *|z80dma:dma_mod|dma_*_cycle}]
set_multicycle_path -from $dma_start -to $dma_data -setup 2
set_multicycle_path -from $dma_start -to $dma_data -hold 1
set_multicycle_path -from [get_clocks {cpu_28}] -through [get_pins -compatibility_mode {*|dma_mod|dma_seq_s.*|q}] -to $dma_data -setup 2
set_multicycle_path -from [get_clocks {cpu_28}] -through [get_pins -compatibility_mode {*|dma_mod|dma_seq_s.*|q}] -to $dma_data -hold 1

# This clock comes late, from logic: some more margin when placing
if {$::quartus(nameofexecutable) == "quartus_fit"} {
    set_clock_uncertainty -add -hold 0.3 -to [get_clocks {cpu_3m5}]
}
