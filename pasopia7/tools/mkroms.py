#!/usr/bin/env python3
"""Makes the ROM files of the core from the ROM sets of MAME.

    tools/mkroms.py pasopia7.zip pasopia.zip [output folder]

PASOPIA7.ROM: bios.rom + basic.rom + font. PASOPIA7.R01: the ROMs of the original Pasopia, tbasic.rom + font.
PASOPIA7.R02: kanji.rom, that is in pasopia7.zip or in pa7234.zip / pa7246.zip. Both the old sets, with font.rom,
and the new ones are good.
"""
import os
import sys
import zipfile
import zlib

BIOS = ('bios.rom', 0x4000, (0xb8111407,))
BASIC = ('basic.rom', 0x8000, (0x8a58fab6,))
TBASIC = ('tbasic.rom', 0x8000, (0xf53774ff,))
KANJI = ('kanji.rom', 0x20000, (0x6109e308,))
FONTS = (('2732.ic146', 0x1000, (0xaabf66e8,)), ('5t_2716.ic79', 0x800, (0xb5693720,)), ('font.rom', 0x800, (0xa91c45a9,)))


def read(files, rom):
    name, size, crcs = rom
    data = files[name]
    if len(data) != size:
        sys.exit(f'{name}: {len(data)} bytes, expected {size}')
    if zlib.crc32(data) not in crcs:
        print(f'warning: {name} has another CRC, {zlib.crc32(data):08x}')
    return data


def main():
    zips = [a for a in sys.argv[1:] if a.lower().endswith('.zip')]
    out = ([a for a in sys.argv[1:] if a not in zips] + ['.'])[0]
    if not zips:
        sys.exit(__doc__)
    for z in zips:
        with zipfile.ZipFile(z) as f:
            files = {os.path.basename(n).lower(): f.read(n) for n in f.namelist()}
        font = next((read(files, r) for r in FONTS if r[0] in files), None)
        todo = {}
        if 'bios.rom' in files and font:
            todo['PASOPIA7.ROM'] = read(files, BIOS) + read(files, BASIC) + font.ljust(0x1000, b'\0')
        if 'tbasic.rom' in files and font:
            todo['PASOPIA7.R01'] = read(files, TBASIC) + font[:0x800]
        if 'kanji.rom' in files:
            todo['PASOPIA7.R02'] = read(files, KANJI)
        if not todo:
            print(f'{z}: no ROMs of these computers')
        for name, data in todo.items():
            with open(os.path.join(out, name), 'wb') as f:
                f.write(data)
            print(f'{name}: {len(data)} bytes')


if __name__ == '__main__':
    main()
