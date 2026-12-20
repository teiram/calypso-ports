#!/bin/bash
# The core with the ROM file against the original one: run.sh <rom> <ms> <folder>
# Needs verilator and ghdl. The picture is shot.ppm. banks.asm is a test of the writes to
# several banks: z80asm -b banks.asm, and the result with zeros up to 32 KB
P=$(cd "$(dirname "$0")/.." && pwd); R=$(realpath "$1"); B=${3:-$(mktemp -d)}; mkdir -p "$B/g"; B=$(realpath "$B"); T=$P/../common/T80
if [ ! -f "$B/cpu.v" ]; then
    for f in T80_Pack T80_ALU T80_MCode T80_Reg T80 T80pa; do sed -E 's/^(\s*)alu(\s*:)/\1alui\2/I' $T/$f.vhd > "$B/$f.vhd"; ghdl -a --std=08 -fsynopsys -frelaxed --workdir="$B/g" "$B/$f.vhd" 2> "$B/ghdl.log" || { cat "$B/ghdl.log"; exit 1; }; done
    ghdl --synth --std=08 -fsynopsys -frelaxed --workdir="$B/g" --out=verilog T80pa 2> "$B/ghdl.log" > "$B/cpu.v" || { tail -5 "$B/ghdl.log"; exit 1; }
fi
sed -i -E "s/\\\\(do|reg|bit|int|type)\b/x_\1/g" "$B/cpu.v"
sed 's/^module lynx$/module lynx_ref/' "$P/lynx128/lynx.v" > "$B/ref.v"
verilator --binary --timing -j 8 -O3 -MAKEFLAGS "OPT_FAST='-O3 -march=native'" --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-INITIALDLY +1364-2005ext+v \
    --top-module tb --Mdir "$B/obj" "$P"/sim/{tb,sdram_model}.sv "$P/rtl/lynx_ram.sv" "$P/lynx.v" "$B/ref.v" "$B/cpu.v" "$P"/lynx128/{cpu,video,UM6845R}.v > "$B/vl.log" 2>&1 || { grep -E '%Error|error:' "$B/vl.log" | head; exit 1; }
cd "$B" && ./obj/Vtb +rom="$R" +ms=${2:-20} +out=shot.ppm
