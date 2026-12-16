#!/bin/bash
# Builds the simulation into the given folder.
#   sim/build.sh /tmp/altair && cd /tmp/altair && obj/Vtb 2 out.ppm 'z~' killbits.rom
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"
P="$PWD"
python3 - "$OUT/font.hex" <<'P'
import re, sys
m = [0] * 2048
rad = 'HEX'
for l in open('rom/font/wang-font.mif'):
    r = re.match(r'\s*DATA_RADIX\s*=\s*(\w+)', l)
    if r: rad = r.group(1)
    a = re.match(r'\s*\[?([0-9A-Fa-f]+)(?:\.\.([0-9A-Fa-f]+)\])?\s*:\s*([^;]+);', l)
    if a:
        base = {'HEX': 16, 'BIN': 2, 'UNS': 10}[rad]
        v = [int(x, base) for x in a.group(3).split()]
        s = int(a.group(1), AR); e = int(a.group(2), AR) if a.group(2) else s + len(v) - 1
        for i in range(s, e + 1): m[i] = v[(i - s) % len(v)]
    r = re.match(r'\s*ADDRESS_RADIX\s*=\s*(\w+)', l)
    if r: AR = {'HEX': 16, 'UNS': 10}[r.group(1)]
open(sys.argv[1], 'w').write('\n'.join('%x' % x for x in m))
P
# Verilator gives the initial value of a register declared inside a block at every clock
mkdir -p "$OUT/rtl"
for f in rtl/*.sv rtl/panel/{panel,panel_video,clicker}.sv rtl/panel/{debouncer,deposit,deposit_next,examine,examine_next,sense_switch}.v \
    rtl/terminal/{terminal,beeper}.sv; do
    sed -E "s/^(\s+reg [^=;]*[^=; ]) *= *[^;]*;/\1;/" $f > "$OUT/rtl/$(basename $f)"
done
cd "$OUT"; ln -sfn "$P/rom" rom; ln -sfn "$P/Altair8800_Mister" Altair8800_Mister
verilator --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    --top-module tb --Mdir obj -CFLAGS -O2 $P/sim/tb.sv $P/sim/models.v rtl/*.sv rtl/*.v \
    $P/Altair8800_Mister/rtl/core/vm80a.v $P/sim/main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
