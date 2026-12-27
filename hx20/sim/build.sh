#!/bin/bash
# sim/build.sh <folder> [CE_INC]: builds the simulation of the machine. By default the CPUs run 2.5 times faster than the
# real ones; with 0x0c9539b9 at their speed.
set -e
P="$(cd "$(dirname "$0")/.." && pwd)"; U=$P/HX20_MiSTer/rtl; mkdir -p "$1"; cd "$1"
verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --x-initial fast --x-assign fast --no-assert -DSYNTHESIS \
    -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O2 OPT_GLOBAL=-O3" -CFLAGS "-O3 -march=native" --top-module tb -GCE_INC=$((${2:-0x20000000})) --Mdir obj \
    $U/cpu/hd6301/*.sv $U/hx20_lcd_video.sv $U/epsp_device.sv $U/hx20_display.sv $U/hx20_microcassette.sv $U/hx20_tape_player.sv $P/HX20_memory_shared.sv $P/hx20_key_pacer.sv $P/hx20_backup.sv $P/tf20.sv $P/tf20_drive.sv $U/tf20/upd7201.sv $U/tf20/upd765.sv $P/HX20_MiSTer/sim/tf20/t80pa_ghdl.v $P/rtl/*.sv $P/sim/altsyncram.v $P/sim/tb.sv $P/sim/sim.cpp -o sim > verilator.log 2>&1 \
    || { grep -E '%Error|error:' verilator.log | head -20; exit 1; }
grep -E 'LATCH|WIDTH|PINMISSING|IMPLICIT' verilator.log | grep "$P/rtl" | head || true
