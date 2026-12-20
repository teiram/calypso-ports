#!/bin/bash
# Random test of the SDRAM controller and its ports: ./run.sh [seeds] [ms]
SIM=$(cd "$(dirname "$0")" && pwd); B=${BUILD:-$SIM/build}; mkdir -p "$B"; cd "$B"
verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-INITIALDLY \
        --top-module tb_sdram --Mdir sim -GMS=${2:-9} "$SIM/tb_sdram.sv" "$SIM/sdram_model.sv" \
        "$SIM"/../rtl/{frame_gen,sdram_x16,vram_reader,vram_cpu}.sv > sim.log 2>&1 || { grep -m5 "%Error" sim.log; exit 1; }
rm -f s?.out
for s in $(seq 1 ${1:-4}); do ( ./sim/Vtb_sdram +verilator+seed+$s > s$s.out 2>&1 ) & done
wait; grep -hv finish s?.out
