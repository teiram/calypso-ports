#!/bin/bash
# Builds the simulation into the given folder.
#   sim/build.sh /tmp/mb && cd /tmp/mb && obj/Vtb 8 out 'print 1+1|' tape.wav
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"
U=BasicMasterJr_MiSTer/rtl
cp $U/*.mem "$OUT"
P="$PWD"; cd "$OUT"
verilator --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    --top-module tb --Mdir obj -CFLAGS -O2 $P/sim/tb.sv $P/rtl/*.sv $P/m6800.sv $P/$U/rom.v $P/sim/main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
