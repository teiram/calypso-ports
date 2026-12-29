#!/bin/sh
# Builds the lockstep test: ./build.sh <palo sources> <build folder>
# The sources are those of https://github.com/hsnaves/palo, commit 5998a08, with
# palo.patch. Run the test from the folder of the port
set -e
cd "$(dirname "$0")/.."
PALO=$1
OUT=$2
mkdir -p "$OUT"
for f in simulator/simulator simulator/disk simulator/display simulator/ethernet simulator/keyboard \
         simulator/mouse simulator/intr simulator/rom common/serdes common/string_buffer common/utils \
         microcode/microcode microcode/nova; do
    gcc -O2 -w -I"$PALO" -c "$PALO/$f.c" -o "$OUT/$(basename $f).o"
done
verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-WIDTH --top-module alto_tb \
    -CFLAGS "-std=c++17 -O3 -march=native -I$PALO" -Mdir "$OUT/obj" -o "$OUT/cosim" sim/public.vlt sim/alto_tb.sv sim/sdram_chip.sv rtl/alto_*.sv "$PWD/sim/cosim.cpp" "$OUT"/*.o
