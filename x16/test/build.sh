#!/bin/bash
# Builds the test program: test.hex for the ROM of 8 KB in rtl/x16_core.sv,
# and short.hex with shorter checks at the start, for the simulation
cd "$(dirname "$0")"
python3 - <<'P'
import re
glyph = {}
for m in re.finditer(r"10'h([0-9a-f]+): bits <= 5'h([0-9a-f]+)", open('../../psram-explorer/rtl/font_rom.sv').read()):
    a = int(m[1], 16); glyph.setdefault(a >> 3, [0] * 8)[a & 7] = int(m[2], 16) << 2
out = ['font:']
for c in range(32, 128): out.append('        .byte ' + ','.join('$%02X' % b for b in glyph.get(c if c < 96 else c - 32, [0] * 8)))
out.append('ball:')
for y in range(32):
    row = []
    for x in range(32):
        d = ((x - 15.5) ** 2 + (y - 15.5) ** 2) ** .5
        l = max(0, 1 - ((x - 10) ** 2 + (y - 10) ** 2) ** .5 / 24)
        row.append(0 if d > 15.5 else 16 + min(15, 1 + int(l * 15)))
    out.append('        .byte ' + ','.join(map(str, row)))
open('data.inc', 'w').write('\n'.join(out) + '\n')
P
for v in test short; do
    ca65 $([ $v = short ] && echo -D SHORT) test.s -o $v.o && ld65 -C test.cfg $v.o -o $v.bin && xxd -p -c1 $v.bin > $v.hex && rm -f $v.o $v.bin
done
rm -f data.inc
wc -l *.hex
