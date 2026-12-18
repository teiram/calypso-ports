#!/bin/bash
# Builds the simulation into the given folder.
# FAST=1 makes the disk seek and find its sectors at once.
#   sim/build.sh /tmp/qx && cd /tmp/qx && DISK0=cpm.dsk obj/Vtb 8 out "~~dir|"
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT/rom"
cp rom/*.hex "$OUT/rom"
T=../common/T80
# the converter gives the outputs of this instance the names of other signals
sed -E 's/^(\s*)alu(\s*:\s*)/\1alu_i\2/I' T80.vhd > "$OUT/T80.vhd"
ghdl --synth --std=08 -fsynopsys --out=verilog $T/T80_Pack.vhd $T/T80_MCode.vhd $T/T80_ALU.vhd $T/T80_Reg.vhd "$OUT/T80.vhd" $T/T80pa.vhd -e T80pa 2> "$OUT/ghdl.log" | sed -E 's/\\reg /regs_o /g; s/\bdo\b/do_o/g' > "$OUT/t80.v"
P="$PWD"; cd "$OUT"
verilator --cc --exe --build -j 6 -O3 --inline-mult 5000 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    --top-module tb -GFAST_DISK=${FAST:-0} --Mdir obj -CFLAGS "-O3 -march=native" -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" $P/sim/tb.sv $P/u765.sv $P/rtl/*.sv t80.v $P/sim/main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
