#!/bin/bash
# sim/build.sh <folder>: builds the test of the controller
set -e
D="$(cd "$(dirname "$0")/.." && pwd)"; mkdir -p "$1"; cd "$1"
verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --x-initial fast \
    --top-module floppy --Mdir obj -CFLAGS "-O3 -march=native" $D/floppy.sv $D/sim/test.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
