#!/usr/bin/env python3
# Writes the testbench images (one hex byte per line) into the given folder:
#   unit.hex: program exercising RIM/SIM, the RST 5.5/6.5/7.5 vectors and priority, SOD/SID, TRAP
#   mos.hex:  the MOS ROM set #1 (6 KB), if the ROM folder is given
import sys

out = sys.argv[1]

m = bytearray(0x50)
m[0:3] = bytes([0xC3, 0x50, 0x00])                          # JMP 0050
for v in (0x24, 0x2C, 0x34, 0x3C):                          # MVI A,v; OUT F2; EI; RET
    m[v:v + 6] = bytes([0x3E, v, 0xD3, 0xF2, 0xFB, 0xC9])
m += bytes([
    0x31, 0x00, 0x20,                                       # LXI SP,2000
    0x3E, 0x18, 0x30,                                       # SIM 18: unmask all, reset 7.5
    0xFB,                                                   # EI
    0x3E, 0x01, 0xD3, 0xF1,                                 # stimulus 1: 5.5, 6.5, 7.5 together
    0x76, 0, 0, 0,                                          # HLT
    0x3E, 0x0D, 0x30,                                       # SIM 0D: only 6.5
    0x3E, 0x02, 0xD3, 0xF1, 0, 0, 0, 0,                     # stimulus 2: 5.5 and 7.5 (masked)
    0x20, 0xD3, 0xF0,                                       # RIM: expect 5D
    0x3E, 0x1B, 0x30,                                       # SIM 1B: reset 7.5, only 7.5
    0x20, 0xD3, 0xF0,                                       # RIM: expect 1B
    0x3E, 0xC0, 0x30,                                       # SIM C0: SOD = 1
    0x3E, 0x03, 0xD3, 0xF1, 0, 0, 0, 0, 0, 0,               # stimulus 3: SID = 1, TRAP
    0x20, 0xD3, 0xF0,                                       # RIM: expect 8B
    0x3E, 0x04, 0xD3, 0xF1, 0x76])                          # end
open(out + '/unit.hex', 'w').write(''.join('%02X\n' % b for b in m))

if len(sys.argv) > 2:
    rom = b''
    for f in ('caap_06_00_17.bin', 'caap_05_01_12.bin', 'caap_04_01_03.bin'):
        rom += open(sys.argv[2] + '/' + f, 'rb').read()
    open(out + '/mos.hex', 'w').write(''.join('%02X\n' % b for b in rom))
