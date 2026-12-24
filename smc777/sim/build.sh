#!/bin/bash
# sim/build.sh <folder>: builds the simulation of the machine
set -e
P="$(cd "$(dirname "$0")/.." && pwd)"; mkdir -p "$1"; cd "$1"; C=$P/../common; U=$P/SonySMC777_MiSTer/rtl
if [ ! -s t80s.v ]; then
    for f in T80_Pack T80_MCode T80_ALU T80_Reg T80 T80s; do ghdl -a --std=08 -fsynopsys -frelaxed $C/T80/$f.vhd; done
    ghdl --synth --std=08 -fsynopsys -frelaxed --out=verilog T80s > raw.v
    python3 $P/sim/ports.py raw.v > t80s.v
fi
verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --x-initial fast --no-assert -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O2 OPT_GLOBAL=-O3" --x-assign fast -DVERILATOR \
    -I$U --top-module tb --Mdir obj -CFLAGS "-O3 -march=native" t80s.v $P/smc777.sv $P/rtl/memory.sv $P/rtl/smc777_fdc.sv $P/rtl/vga_lines.sv $P/rtl/dpram.v \
    $C/floppy/floppy.sv $U/smc777_kbd.sv $U/smc777_mouse.sv $P/mc6845.v $U/sn76496/sn76496.v $P/sim/tb.sv $P/sim/sim.cpp -o sim > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log | head; exit 1; }
