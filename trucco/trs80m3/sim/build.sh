#!/bin/bash
# Builds the simulation into the given folder.
#   sim/build.sh /tmp/trs && cd /tmp/trs && obj/Vtb 10 '' ldos.dsk
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"
S=../Multicore/Computers/TRS80m3/src
for f in $S/T80/t80_pack.vhd $S/T80/t80_alu.vhd $S/T80/t80_mcode.vhd $S/T80/t80_reg.vhd $S/T80/t80.vhd $S/T80/t80a.vhd \
    $S/ram/dpram.vhd $S/rom/tile_rom.vhd $S/video/trs_video.vhd trs80.vhd; do
    # no tri-states
    sed -E "s/'Z'/'0'/g; s/^(\s*)alu *: *T80_ALU/\1u_alu : T80_ALU/I" $f > "$OUT/$(basename $f)"
done
grep -oE 'x"[0-9A-Fa-f]{2}"' $S/rom/rom.vhd | cut -c3-4 > "$OUT/rom.hex"
cp sim/tb.sv sim/main.cpp "$OUT"; D="$PWD/rtl/disk.sv"
cd "$OUT"; rm -f *.cf
F="--std=08 -fsynopsys -fexplicit -frelaxed"
ghdl -a $F t80_pack.vhd t80_alu.vhd t80_mcode.vhd t80_reg.vhd t80.vhd t80a.vhd dpram.vhd tile_rom.vhd trs_video.vhd trs80.vhd 2> analyse.log || { cat analyse.log; exit 1; }
ghdl --synth $F --latches --out=verilog trs80 2> synth.log | sed -E 's/\\reg /regs_o /g; s/\bdo\b/do_o/g; s/\bbreak\b/break_o/g' > core.v
verilator --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    --top-module tb --Mdir obj -CFLAGS -O2 tb.sv core.v "$D" main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
