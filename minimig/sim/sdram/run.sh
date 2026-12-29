#!/bin/sh
# SDRAM and PSRAM controllers and CPU cache against models of both chips, with the timing of the board
cd "$(dirname "$0")"; W=$(mktemp -d); U=../../MinimigAGA-MiST-TC64/rtl/sdram; P=../../../common/psram
python3 prepare.py ${1:-../../sdram_ctrl.v} $W/ctrl.v ctrl; python3 prepare.py $U/cpu_cache_new.v $W/cache.v cache
iverilog -g2012 -DSOC_SIM -DLEAD=2.232 -DGAP=4 $NOPACK -I. -s tb -o $W/tb sdram_tb.v sdram_8mb_model.v $W/ctrl.v $W/cache.v dpram_*.v ../../psram_fastram.sv $P/psram.sv $P/sim/psram_model.v $P/sim/altddio_out.v 2>&1 | grep -i error
timeout ${T:-100} vvp -n $W/tb > $W/log; grep -E "OK|ERROR|wrong|HANGS|FAILED|powerpack|per line|expected|PSRAM:" $W/log | head -40; rm -r $W
