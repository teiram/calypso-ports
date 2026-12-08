#!/usr/bin/env python3
# Converts alphatronic P2 disk images (IMD, CPCEMU DSK, Extended DSK) to the raw image the core
# mounts: 40 tracks, sides interleaved per track, sectors 1-16 of 256 bytes in order.
# Single-sided disks give 163840 bytes, double-sided 327680. Missing sectors are filled with E5.
# usage: disk2img.py input output.img
import sys

TRACKS = 40
SECTORS = 16
SIZE = 256


def read_imd(d):
    i = d.index(0x1A) + 1
    secs = {}
    while i < len(d):
        mode, cyl, head, nsec, n = d[i:i + 5]
        i += 5
        smap = list(d[i:i + nsec])
        i += nsec
        if head & 0x80:
            i += nsec
        if head & 0x40:
            i += nsec
        size = 128 << n
        for s in smap:
            t = d[i]
            i += 1
            if t == 0:
                data = None
            elif t in (1, 3, 5, 7):
                data = d[i:i + size]
                i += size
            else:
                data = bytes([d[i]]) * size
                i += 1
            if data is not None:
                secs[(cyl, head & 1, s)] = data
    return secs


def read_dsk(d):
    ext = d.startswith(b'EXTENDED')
    tracks, sides = d[0x30], d[0x31]
    secs = {}
    off = 0x100
    for t in range(tracks * sides):
        tsize = d[0x34 + t] * 256 if ext else int.from_bytes(d[0x32:0x34], 'little')
        if tsize == 0:
            continue
        tr = d[off:off + tsize]
        if tr.startswith(b'Track-Info'):
            n = tr[0x15]
            p = 0x100
            for k in range(n):
                c, h, r, sz = tr[0x18 + 8 * k:0x1C + 8 * k]
                alen = int.from_bytes(tr[0x1E + 8 * k:0x20 + 8 * k], 'little') if ext else 128 << tr[0x14]
                secs[(c, h, r)] = tr[p:p + min(alen, 128 << sz)]
                p += alen
        off += tsize
    return secs


d = open(sys.argv[1], 'rb').read()
secs = read_imd(d) if d.startswith(b'IMD') else read_dsk(d)
sides = 2 if any(h == 1 and len(v) == SIZE for (c, h, r), v in secs.items()) else 1
out = bytearray()
missing = 0
for t in range(TRACKS):
    for h in range(sides):
        for s in range(1, SECTORS + 1):
            v = secs.get((t, h, s))
            if v is None or len(v) != SIZE:
                missing += 1
                v = b'\xE5' * SIZE
            out += v
open(sys.argv[2], 'wb').write(out)
print('%s: %d side(s), %d bytes, %d sectors missing' % (sys.argv[2], sides, len(out), missing))
