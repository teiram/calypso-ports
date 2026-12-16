#!/bin/bash
# Builds the simulation into the given folder.
#   sim/build.sh /tmp/pmd && cd /tmp/pmd && PACK=basic.rmm TAPE=game.pmd obj/Vtb 8 out 'print 1+1|'
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT/rom"
U=PMD85_MiSTer/rtl
cp rom/*.hex "$OUT/rom"
# verilator does not take arrays of wires with a value, nor <= in always_comb
sed -E "s/^wire +phases\[8\]/localparam bit phases[8]/; s/^wire \[1:0\] env\[/localparam bit [1:0] env[/; s/^wire \[3:0\] levels/localparam bit [3:0] levels/; s/: outmix <=/: outmix =/" $U/saa1099.sv > "$OUT/saa1099.sv"
P="$PWD"; cd "$OUT"
verilator --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    --top-module tb --Mdir obj -CFLAGS -O2 $P/sim/tb.sv $P/rtl/*.sv $P/$U/vm80a.v $P/$U/K580vi53.v saa1099.sv $P/sim/main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
