#!/usr/bin/env python3
# Synthetic game file in the generator.html layout and its reference rendering.
#   mkgame.py out.bin ref.ppm   (segment state as in tb_video.sv)
import random, sys

W, H = 720, 480
random.seed(1)

seg_a = [0xA5C3 ^ (r * 0x1111) for r in range(4)]
seg_b = [0x0FF0 ^ (r * 0x2222) for r in range(4)]
seg_s = 0b0101

def seg_on(m):
    i, col, row = m >> 6, (m >> 2) & 15, m & 3
    if i == 0: return (seg_a[row] >> col) & 1
    if i == 1: return (seg_b[row] >> col) & 1
    if i == 2: return (seg_s >> row) & 1
    return 0

conf = bytes([0x00] + [0x56, 0x78, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff])
pal = [(random.randrange(256), random.randrange(256), random.randrange(256)) for _ in range(256)]
img = bytearray()
idx = []
for y in range(H):
    for x in range(W):
        if (x // 16 + y // 16) % 3 == 0:
            m = 0xff
        else:
            m = random.randrange(256)
        on = (x * 7 + y * 3) & 0xff
        off = random.randrange(256)
        img += bytes([m, on, off])
        idx.append(on if seg_on(m) else off)

size = len(img) - 1
rom = bytes(random.randrange(256) for _ in range(4096))
data = bytes([0x01, len(conf)]) + conf + size.to_bytes(4, 'big') + img
data += bytes(c for p in pal for c in p) + rom + bytes(26)
open(sys.argv[1], 'wb').write(data)

with open(sys.argv[2], 'wb') as f:
    f.write(b'P6\n%d %d\n255\n' % (W, H))
    f.write(bytes(c for i in idx for c in pal[i]))
