#!/bin/bash
# Builds the simulation into the given folder.
#   sim/build.sh /tmp/qx && cd /tmp/qx && DISK0=cpm.dsk obj/Vtb 8 out "~~dir|"
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT/rom"
cp rom/*.hex "$OUT/rom"
T=../common/T80
# the converter gives the outputs of this instance the names of other signals
sed -E 's/^(\s*)alu(\s*:\s*)/\1alu_i\2/I' T80.vhd > "$OUT/T80.vhd"
ghdl --synth --std=08 -fsynopsys --out=verilog $T/T80_Pack.vhd $T/T80_MCode.vhd $T/T80_ALU.vhd $T/T80_Reg.vhd "$OUT/T80.vhd" $T/T80pa.vhd -e T80pa 2> "$OUT/ghdl.log" | sed -E 's/\\reg /regs_o /g; s/\bdo\b/do_o/g' > "$OUT/t80.v"
K=../common/t48/rtl/vhdl
ghdl --synth --std=08 -fsynopsys -frelaxed --out=verilog $(for f in t48_pack-p alu_pack-p cond_branch_pack-p decoder_pack-p pmem_ctrl_pack-p dmem_ctrl_pack-p t48_comp_pack-p t48_tb_pack-p t48_core_comp_pack-p bus_mux alu clock_ctrl db_bus int cond_branch decoder dmem_ctrl p1 p2 pmem_ctrl psw timer t48_core; do echo $K/$f.vhd; done) -e t48_core 2> "$OUT/ghdl48.log" | sed -E 's/\bdo\b/do_o/g' > "$OUT/t48.v"
P="$PWD"; cd "$OUT"
verilator --cc --exe --build -j 6 -O3 --inline-mult 5000 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    --top-module tb --Mdir obj -CFLAGS "-O3 -march=native" -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" $P/sim/tb.sv $P/u765.sv $P/rtl/*.sv t80.v t48.v $P/sim/main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
