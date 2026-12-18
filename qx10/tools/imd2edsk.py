#!/usr/bin/env python3
"""Converts ImageDisk images (.imd) to EDSK (.dsk), the format that the core reads.
Use: imd2edsk.py image.imd [image.dsk]"""
import sys

SIZES = [128, 256, 512, 1024, 2048, 4096, 8192]


def read_imd(data):
    if data[:4] != b'IMD ':
        sys.exit('not an ImageDisk image')
    pos = data.index(b'\x1a') + 1
    tracks = {}
    while pos < len(data):
        mode, cyl, head, count, size = data[pos:pos + 5]
        pos += 5
        ids = data[pos:pos + count]
        pos += count
        cyls = [cyl] * count
        heads = [head & 1] * count
        if head & 0x80:
            cyls = data[pos:pos + count]
            pos += count
        if head & 0x40:
            heads = data[pos:pos + count]
            pos += count
        if size == 0xff:
            sys.exit('tracks with sectors of several sizes are not supported')
        sectors = []
        for i in range(count):
            kind = data[pos]
            pos += 1
            length = SIZES[size]
            if kind == 0:  # unreadable: no data
                body = bytes(length)
            elif kind & 1:
                body = data[pos:pos + length]
                pos += length
            else:
                body = bytes([data[pos]]) * length
                pos += 1
            st1 = 0x20 if kind in (0, 5, 6, 7, 8) else 0
            st2 = (0x20 if st1 else 0) | (0x40 if kind in (3, 4, 7, 8) else 0)
            sectors.append((cyls[i], heads[i], ids[i], size, st1, st2, body))
        tracks[(cyl, head & 1)] = sectors
    return tracks


def write_edsk(tracks):
    cyls = max(c for c, h in tracks) + 1
    sides = max(h for c, h in tracks) + 1
    table = bytearray(cyls * sides)
    out = bytearray()
    for c in range(cyls):
        for h in range(sides):
            sectors = tracks.get((c, h))
            if not sectors:
                continue
            body = b''.join(s[6] for s in sectors)
            body += bytes(-len(body) % 256)
            info = bytearray(256)
            info[0:12] = b'Track-Info\r\n'
            info[16:18] = bytes([c, h])
            info[20:24] = bytes([sectors[0][3], len(sectors), 0x4e, 0xe5])
            for i, s in enumerate(sectors):
                info[24 + 8 * i:32 + 8 * i] = bytes(s[:6]) + len(s[6]).to_bytes(2, 'little')
            table[c * sides + h] = (256 + len(body)) // 256
            out += info + body
    head = bytearray(256)
    head[0:34] = b'EXTENDED CPC DSK File\r\nDisk-Info\r\n'
    head[34:48] = b'imd2edsk'.ljust(14)
    head[48:50] = bytes([cyls, sides])
    head[52:52 + len(table)] = table
    return bytes(head + out)


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    source = sys.argv[1]
    target = sys.argv[2] if len(sys.argv) > 2 else source.rsplit('.', 1)[0] + '.dsk'
    with open(source, 'rb') as f:
        image = write_edsk(read_imd(f.read()))
    with open(target, 'wb') as f:
        f.write(image)
