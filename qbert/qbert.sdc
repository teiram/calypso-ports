create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks pll|altpll_component|auto_generated|pll1|clk[*]]


# SDRAM delays
set_input_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[4]}] -reference_pin [get_ports {SDRAM_CLK}] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[4]}] -reference_pin [get_ports {SDRAM_CLK}] -min 3.2 [get_ports SDRAM_DQ[*]]

set_output_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[4]}] -reference_pin [get_ports {SDRAM_CLK}] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[4]}] -reference_pin [get_ports {SDRAM_CLK}] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]


# SDRAM: SDRAM_CLK is clk[4], clk_80 (clk[1]) 2.5 ns early, so the data of
# the CL2 edge reaches sd_din before the capturing clk_80 edge.
set_false_path -to [get_ports {SDRAM_CLK}]
# data launched by the SDRAM on clk[4] edge n is captured by sd_din one
# clk_80 edge later (n + 1 in clk[1] terms)
set_multicycle_path -setup -end 2 -from [get_clocks {pll|altpll_component|auto_generated|pll1|clk[4]}] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[1]}]
set_multicycle_path -hold -end 1 -from [get_clocks {pll|altpll_component|auto_generated|pll1|clk[4]}] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[1]}]

# PSRAM (powerpack): program ROM, common/psram/psram.sv on core_clk (100 MHz).
# PSRAM_CLK is core_clk inverted, through an ALTDDIO_OUT in the controller
create_generated_clock -name psram_clk -source [get_pins {pll|altpll_component|auto_generated|pll1|clk[3]}] -invert [get_ports {PSRAM_CLK}]
set_output_delay -clock psram_clk -max  2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
set_output_delay -clock psram_clk -min -2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
set_false_path -from [get_ports {PSRAM_SIO[*]}]

# clk_10 is PLL clk[2].
# Clocks made by logic. The board (a copy of the TTL design) and the top clock
# registers with counter and register outputs; declared here so the fitter
# times the paths between them (unconstrained, the core only worked by chance
# of placement). Clocks from clk_5 registers are declared as clk_5 / 2: their
# edges are clk_5 edges, so the worst-case relationships are the same.
set mb {mylstar_board:mylstar_board}
create_generated_clock -name clk_5 -source [get_pins {clk_5|clk}] -divide_by 2 [get_registers {clk_5}]
# one clk_sys period high every 10 / 56
create_generated_clock -name cpu_clk -source [get_pins {cpu_clk|clk}] -edges {1 3 21} [get_registers {cpu_clk}]
create_generated_clock -name sound_clk -source [get_pins {sound_clk|clk}] -edges {1 3 113} [get_registers {sound_clk}]
# CPU write strobe (A8-A10 latches)
create_generated_clock -name cpu_wr -source [get_pins "${mb}|i8088:B1|biu_min:BIU_CORE|WR_n|clk"] -divide_by 2 [get_registers "${mb}|i8088:B1|biu_min:BIU_CORE|WR_n"]
# video counters and registers on clk_5
create_generated_clock -name v_hblank -source [get_pins "${mb}|x74161:K17|Q\[0\]|clk"] -divide_by 2 [get_registers "${mb}|x74161:K17|Q\[0\]"]
create_generated_clock -name v_j16q1 -source [get_pins "${mb}|x74161:J16|Q\[1\]|clk"] -divide_by 2 [get_registers "${mb}|x74161:J16|Q\[1\]"]
create_generated_clock -name v_g6q3 -source [get_pins "${mb}|x74161:G6|Q\[3\]|clk"] -divide_by 2 [get_registers "${mb}|x74161:G6|Q\[3\]"]
create_generated_clock -name v_g16q1 -source [get_pins "${mb}|G16_Q\[1\]|clk"] -divide_by 2 [get_registers "${mb}|G16_Q\[1\]"]
create_generated_clock -name v_g16q3 -source [get_pins "${mb}|G16_Q\[3\]|clk"] -divide_by 2 [get_registers "${mb}|G16_Q\[3\]"]
create_generated_clock -name v_g17q5 -source [get_pins "${mb}|G17_Q\[5\]|clk"] -divide_by 2 [get_registers "${mb}|G17_Q\[5\]"]

set clk_sys_pll {pll|altpll_component|auto_generated|pll1|clk[0]}
set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks {clk_5 cpu_clk sound_clk cpu_wr v_*}]
# CPU side (clk_sys) into the video clocks: addresses, data and the write
# strobe stay for several clk_10 periods; the edges at 100 ns multiples
# otherwise give a 0 ns relationship from rounding.
set_multicycle_path -setup -end 2 -from [get_clocks [list $clk_sys_pll cpu_wr cpu_clk]] -to [get_clocks [list {pll|altpll_component|auto_generated|pll1|clk[2]} clk_5 v_*]]
set_multicycle_path -hold -end 1 -from [get_clocks [list $clk_sys_pll cpu_wr cpu_clk]] -to [get_clocks [list {pll|altpll_component|auto_generated|pll1|clk[2]} clk_5 v_*]]
# sound board registers change once every 56 clk_sys periods
set_multicycle_path -setup -end 56 -from [get_clocks {sound_clk}] -to [get_clocks $clk_sys_pll]
set_multicycle_path -hold -end 55 -from [get_clocks {sound_clk}] -to [get_clocks $clk_sys_pll]

# clk_80 (clk[1]: SDRAM and scandoubler). What comes from the board and from the
# OSD settings is stable for many clocks, with synchronisers for the signals that
# start something; the sprite data has more than 4 clocks until it is loaded.
set clk_80_pll {pll|altpll_component|auto_generated|pll1|clk[1]}
set_multicycle_path -setup -end 2 -from [get_clocks [list $clk_sys_pll {pll|altpll_component|auto_generated|pll1|clk[2]} clk_5 cpu_wr v_*]] -to [get_clocks $clk_80_pll]
set_multicycle_path -hold -end 1 -from [get_clocks [list $clk_sys_pll {pll|altpll_component|auto_generated|pll1|clk[2]} clk_5 cpu_wr v_*]] -to [get_clocks $clk_80_pll]
set_multicycle_path -setup -start 2 -from [get_clocks $clk_80_pll] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[2]}]
set_multicycle_path -hold -start 1 -from [get_clocks $clk_80_pll] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[2]}]
