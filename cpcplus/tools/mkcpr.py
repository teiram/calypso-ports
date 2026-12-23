#!/usr/bin/env python3
"""BASIC cartridge for the 6128 Plus from the amstrad.rom of the amstrad core.
usage: mkcpr.py AMSTRAD.ROM 6128.CPR"""
import sys
P = 16384
rom = open(sys.argv[1], 'rb').read()
os_rom, basic, amsdos = (rom[i*P:(i+1)*P] for i in range(3))
assert b'BASIC 1.1' in basic + os_rom or b'BASIC' in basic + os_rom, 'no BASIC in this file'
pages = {0: os_rom, 1: basic, 3: amsdos}      # ROM 7 is page 3 in a Plus
body = b'AMS!' + b''.join(b'cb%02d' % n + P.to_bytes(4, 'little') + pages.get(n, bytes(P)) for n in range(4))
open(sys.argv[2], 'wb').write(b'RIFF' + len(body).to_bytes(4, 'little') + body)
