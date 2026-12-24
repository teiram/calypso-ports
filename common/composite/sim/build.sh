#!/bin/bash
# sim/build.sh <folder> <clock in MHz, multiple of 7>: builds the test
D="$(cd "$(dirname "$0")/.." && pwd)"
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style --Mdir "$1/o$2" -GCLK_HZ=${2}000000 -CFLAGS "-O2 -DCLK=${2}000000" $D/composite.sv $D/sim/test.cpp > "$1/build$2.log" 2>&1 || grep -E "rror" "$1/build$2.log" | head
