#!/bin/bash
# The core with the test program: ./run_core.sh <ms> <a picture each n frames> <folder>
# SHORT=1 uses the short checks. Needs verilator and ghdl. The pictures are PPM files
cd "$(dirname "$0")/.."; B=${BUILD:-$PWD/sim/build}; mkdir -p "$B/g"; V=X16_Mister/vera/fpga/source; C=X16_Mister/rtl/cpu/65C816_x16
if [ ! -f "$B/cpu.v" ] || [ P65C816.vhd -nt "$B/cpu.v" ]; then
    for f in $C/{P65816_pkg,BCDAdder,AddSubBCD,ALU,AddrGen,MCode}.vhd P65C816.vhd $C/p65c816_wrap.vhd; do ghdl -a --std=08 -fsynopsys -frelaxed --workdir="$B/g" $f; done 2> /dev/null
    ghdl --synth --std=08 -fsynopsys -frelaxed --workdir="$B/g" --out=verilog p65c816_wrap > "$B/cpu.v" 2> /dev/null
fi
verilator --cc --exe --build -j 12 -O3 -MAKEFLAGS "OPT_FAST='-O3 -march=native'" --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style \
    -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-LATCH -Wno-UNOPTFLAT ${SHORT:++define+SHORT_TEST} --top-module tb_core --Mdir "$B/o" sim/tb_core.sv rtl/*.sv *.v "$B/cpu.v" $V/{reset_sync,mult_accum}.v \
    $V/graphics/{composer,sprite_line_buffer}.v $V/video/video_vga.v $V/audio/*.v $V/spi/spictrl.v "$PWD/sim/tb_core.cpp" > "$B/core.log" 2>&1 || { grep -m5 -E "%Error|error:" "$B/core.log"; exit 1; }
"$B/o/Vtb_core" ${1:-100} ${2:-10} ${3:-.}
