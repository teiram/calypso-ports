#!/usr/bin/env python3
# Builds the ROM files the core loads from MAME's alphatp2.zip (CRCs checked):
#   ALPHATRON.ROM  MOS, 6 KB per ROM set: P2 German (caap04-06), P2 Spanish (p2_es),
#                  P2U German (mos3-p2_sks)
#   ALPHATRON.R01  character ROM, 2 KB per ROM set. No Spanish character ROM has been
#                  dumped: the Spanish slot is the German one with the Spanish letters of the
#                  keyboard drawn in (an approximation, not the original ROM). The P2U uses the
#                  German one, as MAME
#   ALPHATRON.R02  8041 keyboard controller (1 KB)
# usage: mkroms.py alphatp2.zip [output folder]
import os
import sys
import zipfile
import zlib

MOS = [
    [('caap_06_00_17.bin', 0xcb137796), ('caap_05_01_12.bin', 0x98c5ec7a), ('caap_04_01_03.bin', 0xf304c3aa)],
    [('caap_p2_es_1.bin', 0x91b58eb3), ('caap_p2_es_2.bin', 0xf4dfac82), ('caap_p2_es_3.bin', 0x6f6918ba)],
    [('alphatp2u/mos3-p2_sks_1', 0xc98d2982), ('caap_05_02_12.bin', 0x14f19693), ('caap_04_01_03.bin', 0xf304c3aa)],
]
CHAR = [('cajp_01_01_28.bin', 0xd6248209)]

# Spanish glyphs on the codes the Spanish MOS sends for the keycaps (16 rows each, a '#' is a
# dot, the leftmost column is bit 0). The other codes keep the German glyphs: # § ^ ` match.
SPANISH = {
    0x5B: ['..##..#.', '.#..##..', '........', '.#....#.', '.##...#.', '.#.#..#.', '.#..#.#.',
           '.#...##.', '.#....#.', '.#....#.'],                                   # Ñ
    0x5C: ['........', '..####..', '.#....#.', '.#......', '.#......', '.#......', '.#......',
           '.#......', '.#....#.', '..####..', '....#...', '...##...'],           # Ç
    0x5D: ['........', '..###...', '.....#..', '..####..', '.#...#..', '..####..', '........',
           '.#####..'],                                                           # ª
    0x7B: ['........', '..##..#.', '.#..##..', '........', '.#####..', '.#....#.', '.#....#.',
           '.#....#.', '.#....#.', '.#....#.'],                                   # ñ
    0x7C: ['........', '........', '........', '........', '..#####.', '.#......', '.#......',
           '.#......', '.#......', '..#####.', '....#...', '...##...'],           # ç
    0x7D: ['........', '..###...', '.#...#..', '.#...#..', '.#...#..', '..###...', '........',
           '.#####..'],                                                           # º
    0x7E: ['........', '..##..#.', '.#..##..'],                                   # ~
}
KBD = ('p2_keyboard_ip8041a_8278.bin', 0x5db00d85)

z = zipfile.ZipFile(sys.argv[1])
out = sys.argv[2] if len(sys.argv) > 2 else '.'


def get(name, crc):
    d = z.read(name)
    if zlib.crc32(d) != crc:
        sys.exit('%s: CRC %08x, expected %08x' % (name, zlib.crc32(d), crc))
    return d


def spanish(chargen):
    d = bytearray(chargen)
    for code, rows in SPANISH.items():
        rows = rows + ['........'] * (16 - len(rows))
        d[code * 16:code * 16 + 16] = bytes(sum(1 << i for i, c in enumerate(r) if c == '#') for r in rows)
    return bytes(d)


german = get(*CHAR[0])
files = (
    ('ALPHATRON.ROM', b''.join(get(*p) for s in MOS for p in s)),
    ('ALPHATRON.R01', german + spanish(german) + german),
    ('ALPHATRON.R02', get(*KBD)),
)
for fname, data in files:
    open(os.path.join(out, fname), 'wb').write(data)
    print('%s: %d bytes' % (fname, len(data)))
