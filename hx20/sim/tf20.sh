#!/bin/bash
# sim/tf20.sh <folder> <TF-20 ROM> <system disk> [part]..: the test of the MiSTer core with the TF-20 of this port. Parts: boot files format
set -e
P="$(cd "$(dirname "$0")/.." && pwd)"; O=$1; R=$(realpath "$2"); D=$(realpath "$3"); shift 3; mkdir -p "$O"; cd "$O"; U=$P/HX20_MiSTer
[ -x obj/test ] && [ -z "$(find $P/tf20.sv $P/tf20_drive.sv $P/rtl/memory.sv $P/sim/tb_tf20.sv -newer obj/test)" ] || verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-lint -Wno-style --x-assign fast --x-initial fast --Mdir obj --top-module tb_tf20 --prefix Vtf20 \
    -CFLAGS "-O3 -march=native -DKHZ=50000" -MAKEFLAGS "OPT_FAST=-O3" $U/sim/tf20/t80pa_ghdl.v $P/tf20.sv $P/tf20_drive.sv $P/rtl/memory.sv $U/rtl/tf20/upd7201.sv $U/rtl/tf20/upd765.sv $P/sim/tb_tf20.sv $U/sim/tf20/test_tf20.cpp -o test > build.log 2>&1 || { grep -A3 -E '%Error|error:' build.log | head -20; exit 1; }
for p in ${@:-boot files format}; do mkdir -p $p; ./obj/test "$R" "$D" $p $p > $p/log 2>&1 & done; wait
for p in ${@:-boot files format}; do echo "== $p"; cat $p/log; done
