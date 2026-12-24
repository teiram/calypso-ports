create_clock -name "CLK12M" -period 83.333 [get_ports {CLK12M}]
create_clock -name {SPI_SCK}  -period 41.666 [get_ports {SPI_SCK}]

# Automatically constrain PLL and other generated clocks
derive_pll_clocks -create_base_clocks

# Automatically calculate clock uncertainty to jitter and other effects.
derive_clock_uncertainty

set_clock_groups -asynchronous -group [get_clocks {SPI_SCK}] -group [get_clocks pll|altpll_component|auto_generated|pll1|clk[*]]

# SDRAM delays
set_input_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}] -reference_pin [get_ports SDRAM_CLK] -max 6.4 [get_ports SDRAM_DQ[*]]
set_input_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}] -reference_pin [get_ports SDRAM_CLK] -min 3.2 [get_ports SDRAM_DQ[*]]

set_output_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}] -reference_pin [get_ports SDRAM_CLK] -max 1.5 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]
set_output_delay -clock [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}] -reference_pin [get_ports SDRAM_CLK] -min -0.8 [get_ports {SDRAM_D* SDRAM_A* SDRAM_BA* SDRAM_n* SDRAM_CKE}]

# SDRAM_CLK (2.2 ns early) to internal memory clock
set_multicycle_path -from [get_clocks {pll|altpll_component|auto_generated|pll1|clk[0]}] -to [get_clocks {pll|altpll_component|auto_generated|pll1|clk[1]}] -setup 2

# The registers of the VGA pins are in the I/O cells: the signals arrive together, the delay is not important.
set_false_path -to [get_ports {VGA_*}]

#set_multicycle_path -from {video:video|video_mixer:video_mixer|scandoubler:scandoubler|Hq2x:Hq2x|*} -setup 6
#set_multicycle_path -from {video:video|video_mixer:video_mixer|scandoubler:scandoubler|Hq2x:Hq2x|*} -hold 5

# Effective clock is only half of the system clock, so allow 2 clock cycles for the paths in the T80 cpu
set_multicycle_path -from {T80pa:cpu|T80:u0|*} -setup 2
set_multicycle_path -from {T80pa:cpu|T80:u0|*} -hold 1

set_multicycle_path -from {gs:gs|T80pa:cpu|T80:u0|*} -setup 2
set_multicycle_path -from {gs:gs|T80pa:cpu|T80:u0|*} -hold 1

# The CPU of the General Sound goes one step every 8 clocks
set_multicycle_path -from {gs:gs|T80pa:cpu|T80:u0|*} -to {gs:gs|T80pa:cpu|T80:u0|*} -setup 4
set_multicycle_path -from {gs:gs|T80pa:cpu|T80:u0|*} -to {gs:gs|T80pa:cpu|T80:u0|*} -hold 3

# The 16 bit increment (Add19 in T80.vhd) goes to F (INI, OUTI...) and WZ two steps or more after
# the change of IR and F: in the last state of M1, or in M2 and M3
set_multicycle_path -from {T80pa:cpu|T80:u0|IR[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|F[*]} -setup 4
set_multicycle_path -from {T80pa:cpu|T80:u0|IR[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|F[*]} -hold 3
set_multicycle_path -from {T80pa:cpu|T80:u0|F[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|F[*]} -setup 4
set_multicycle_path -from {T80pa:cpu|T80:u0|F[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|F[*]} -hold 3
set_multicycle_path -from {T80pa:cpu|T80:u0|IR[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|WZ[*]} -setup 4
set_multicycle_path -from {T80pa:cpu|T80:u0|IR[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|WZ[*]} -hold 3
set_multicycle_path -from {T80pa:cpu|T80:u0|F[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|WZ[*]} -setup 4
set_multicycle_path -from {T80pa:cpu|T80:u0|F[*]} -through [get_pins {cpu|u0|Add19~*|*}] -to {T80pa:cpu|T80:u0|WZ[*]} -hold 3

# It changes with ce_7mp and enables the CPU with ce_7mn, 8 clocks later
set_multicycle_path -from {ULA:ULA|next_clk_r} -setup 4
set_multicycle_path -from {ULA:ULA|next_clk_r} -hold 3

# Written by an OUT, read by the CPU in the next instructions
set_multicycle_path -from {page_reg*} -to {T80pa:cpu|*} -setup 2
set_multicycle_path -from {page_reg*} -to {T80pa:cpu|*} -hold 1
set_multicycle_path -from {turbosound:turbosound|YM2149:*|addr[*]} -to {T80pa:cpu|*} -setup 2
set_multicycle_path -from {turbosound:turbosound|YM2149:*|addr[*]} -to {T80pa:cpu|*} -hold 1

set_multicycle_path -from {fdd_drive1 fdd_side} -to {T80pa:cpu|*} -setup 2
set_multicycle_path -from {fdd_drive1 fdd_side} -to {T80pa:cpu|*} -hold 1
set_multicycle_path -from {dandanator_pager:dandanator|page[*]} -setup 2
set_multicycle_path -from {dandanator_pager:dandanator|page[*]} -hold 1

# The CPU is stopped when the speed changes
set_multicycle_path -from {turbo[*]} -to {T80pa:cpu|*} -setup 2
set_multicycle_path -from {turbo[*]} -to {T80pa:cpu|*} -hold 1

# Options of the OSD and the model, that changes in a reset
set_multicycle_path -from {user_io:user_io|status[*]} -setup 4
set_multicycle_path -from {user_io:user_io|status[*]} -hold 3
set_multicycle_path -from {plus3 plus3~* zx48 p1024 pf1024} -setup 4
set_multicycle_path -from {plus3 plus3~* zx48 p1024 pf1024} -hold 3

# The pixels of the scandoubler are 4 clocks apart or more
set_multicycle_path -from {mist_video:mist_video|scandoubler:scandoubler|scandoubler_linedouble:linedoubler|altsyncram:sd_buffer_rtl_0|*} -to {mist_video:mist_video|scandoubler:scandoubler|scandoubler_linedouble:linedoubler|*_mul[*]} -setup 2
set_multicycle_path -from {mist_video:mist_video|scandoubler:scandoubler|scandoubler_linedouble:linedoubler|altsyncram:sd_buffer_rtl_0|*} -to {mist_video:mist_video|scandoubler:scandoubler|scandoubler_linedouble:linedoubler|*_mul[*]} -hold 1

# These counters go with ce_8m
set_multicycle_path -from {fdc1772:fdc1772|floppy:*|clk_cnt[*]} -to {fdc1772:fdc1772|floppy:*|clk_cnt[*]} -setup 4
set_multicycle_path -from {fdc1772:fdc1772|floppy:*|clk_cnt[*]} -to {fdc1772:fdc1772|floppy:*|clk_cnt[*]} -hold 3
set_multicycle_path -from {fdc1772:fdc1772|floppy:*|rate[*]} -to {fdc1772:fdc1772|floppy:*|clk_cnt[*]} -setup 4
set_multicycle_path -from {fdc1772:fdc1772|floppy:*|rate[*]} -to {fdc1772:fdc1772|floppy:*|clk_cnt[*]} -hold 3

# The next byte of the tape comes 2 clocks later or more
set_multicycle_path -from {smart_tape:tape|tape:tape|tzxplayer:tzxplayer|tzx_offset[*]} -to {smart_tape:tape|tape:tape|tzxplayer:tzxplayer|*} -setup 2
set_multicycle_path -from {smart_tape:tape|tape:tape|tzxplayer:tzxplayer|tzx_offset[*]} -to {smart_tape:tape|tape:tape|tzxplayer:tzxplayer|*} -hold 1

# They change in the first state of M1, with nMREQ, and the opcode is taken at the end of the second one
set_multicycle_path -from {trdos_en plusd_mem} -to {T80pa:cpu|T80:u0|IR[*]} -setup 2
set_multicycle_path -from {trdos_en plusd_mem} -to {T80pa:cpu|T80:u0|IR[*]} -hold 1

# The data changes when the clock of the SPI falls, and the card reads it when it rises, one clock later
set_multicycle_path -from {divmmc:divmmc|spi:spi|io_byte[7]} -to {sd_card:sd_card|*} -setup 2
set_multicycle_path -from {divmmc:divmmc|spi:spi|io_byte[7]} -to {sd_card:sd_card|*} -hold 1

# The controller of the +3 goes with ce_cpu
set_multicycle_path -from {u765:u765|ds0} -to {u765:u765|sd_lba[*]} -setup 2
set_multicycle_path -from {u765:u765|ds0} -to {u765:u765|sd_lba[*]} -hold 1

# They only change when a disk is mounted
set_multicycle_path -from {plusd_mounted plus3_fdd_ready user_io:user_io|img_size[*]} -setup 4
set_multicycle_path -from {plusd_mounted plus3_fdd_ready user_io:user_io|img_size[*]} -hold 3

# The CE is only active in every 2 clocks, so allow 2 clock cycles
set_multicycle_path -to {smart_tape:tape|tape:tape|addr[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|addr[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|read_cnt[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|read_cnt[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|blocksz[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|blocksz[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|timeout[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|timeout[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|pilot[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|pilot[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|tick[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|tick[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|blk_list[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|blk_list[*]} -hold 1
set_multicycle_path -to {smart_tape:tape|tape:tape|bitcnt[*]} -setup 2
set_multicycle_path -to {smart_tape:tape|tape:tape|bitcnt[*]} -hold 1

# The effective clock fo the AY chips are 112/1.75=64 cycles, so allow at least 2 cycles for the paths
set_multicycle_path -to {turbosound:turbosound|YM2149:*} -setup 2
set_multicycle_path -to {turbosound:turbosound|YM2149:*} -hold 1

set_multicycle_path -from {u765:u765|u765_dpram:sbuf|*} -setup 2
set_multicycle_path -from {u765:u765|u765_dpram:sbuf|*} -hold 1
set_multicycle_path -from {u765:u765|altsyncram:image_track_offsets_rtl_0|*} -setup 2
set_multicycle_path -from {u765:u765|altsyncram:image_track_offsets_rtl_0|*} -hold 1
set_multicycle_path -to {u765:u765|i_*} -setup 2
set_multicycle_path -to {u765:u765|i_*} -hold 1
set_multicycle_path -to {u765:u765|i_*[*]} -setup 2
set_multicycle_path -to {u765:u765|i_*[*]} -hold 1
set_multicycle_path -to {u765:u765|pcn[*]} -setup 2
set_multicycle_path -to {u765:u765|pcn[*]} -hold 1
set_multicycle_path -to {u765:u765|ncn[*]} -setup 2
set_multicycle_path -to {u765:u765|ncn[*]} -hold 1
set_multicycle_path -to {u765:u765|state[*]} -setup 2
set_multicycle_path -to {u765:u765|state[*]} -hold 1
set_multicycle_path -to {u765:u765|status[*]} -setup 2
set_multicycle_path -to {u765:u765|status[*]} -hold 1

set_false_path -to {u765:u765|i_rpm_time[*][*][*]}

set_multicycle_path -from {sp0256:sp0256|sp0256_al2_decoded:sp0256_al2_decoded|*} -setup 4
set_multicycle_path -from {sp0256:sp0256|sp0256_al2_decoded:sp0256_al2_decoded|*} -hold 3
set_multicycle_path -from {sp0256:sp0256|filter[*]} -setup 4
set_multicycle_path -from {sp0256:sp0256|filter[*]} -hold 3
set_multicycle_path -to {sp0256:sp0256|audio[*]} -setup 4
set_multicycle_path -to {sp0256:sp0256|audio[*]} -hold 3

set_multicycle_path -from {ULA:ULA|*} -to {mist_video:mist_video|scandoubler:scandoubler|*} -setup 2
set_multicycle_path -from {ULA:ULA|*} -to {mist_video:mist_video|scandoubler:scandoubler|*} -hold 1
set_multicycle_path -from {ULA:ULA|*} -to {mist_video:mist_video|cofi:cofi|*} -setup 2
set_multicycle_path -from {ULA:ULA|*} -to {mist_video:mist_video|cofi:cofi|*} -hold 1

#set_false_path -to [get_ports {VGA_*}]
set_false_path -to [get_ports {LED[*]}]
set_false_path -from [get_ports {UART_RX}]

