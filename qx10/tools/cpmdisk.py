#!/usr/bin/env python3
"""Makes a CP/M 2.2 boot disk of the QX-10 (10 sectors of 512 bytes), with the system of another one.
Use: cpmdisk.py system.dsk target.dsk|target.hfe file...
The HFE is for a floppy emulator in a real computer."""
import os
import struct
import sys

BLOCK = 2048
TRACK = 5120
SYSTEM = 4  # tracks, of 16 sectors of 256 bytes
DIRECTORY = 2  # blocks


def read_edsk(data):
    """List of (cylinder, head, [(c, h, r, n, data)])"""
    if data[:8] != b'EXTENDED':
        sys.exit('not an EDSK image')
    tracks = []
    pos = 256
    for i in range(data[48] * data[49]):
        size = data[52 + i] * 256
        if not size:
            continue
        info = data[pos:pos + 256]
        body = pos + 256
        sectors = []
        for k in range(info[21]):
            c, h, r, n = info[24 + 8 * k:28 + 8 * k]
            sectors.append((c, h, r, n, data[body:body + (128 << n)]))
            body += 128 << n
        tracks.append((info[16], info[17], sectors))
        pos += size
    return tracks


def write_edsk(tracks):
    cylinders = max(t[0] for t in tracks) + 1
    out = bytearray()
    table = bytearray(cylinders * 2)
    for c, h, sectors in tracks:
        body = b''.join(s[4] for s in sectors)
        info = bytearray(256)
        info[0:12] = b'Track-Info\r\n'
        info[16:18] = bytes([c, h])
        info[20:24] = bytes([sectors[0][3], len(sectors), 54 if len(sectors) == 16 else 30, 0xe5])
        for i, s in enumerate(sectors):
            info[24 + 8 * i:32 + 8 * i] = bytes(s[:4]) + bytes(2) + len(s[4]).to_bytes(2, 'little')
        table[c * 2 + h] = (256 + len(body)) // 256
        out += info + body
    head = bytearray(256)
    head[0:34] = b'EXTENDED CPC DSK File\r\nDisk-Info\r\n'
    head[34:48] = b'cpmdisk'.ljust(14)
    head[48:50] = bytes([cylinders, 2])
    head[52:52 + len(table)] = table
    return bytes(head + out)


def crc(data):
    value = 0xffff
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = (value << 1 ^ (0x1021 if value & 0x8000 else 0)) & 0xffff
    return value.to_bytes(2, 'big')


def mfm(sectors, length=6250):
    """Cells of a track, the first one in the lowest bit"""
    cells = []
    last = 0

    def put(data, mark=None):
        nonlocal last
        for byte in data:
            if mark:
                cells.extend(mark >> (15 - i) & 1 for i in range(16))
                last = byte & 1
                continue
            for i in range(7, -1, -1):
                bit = byte >> i & 1
                cells.extend((0 if bit or last else 1, bit))
                last = bit

    put(b'\x4e' * 80 + bytes(12))
    put(b'\xc2' * 3, 0x5224)
    put(b'\xfc' + b'\x4e' * 50)
    for c, h, r, n, data in sectors:
        field = bytes([0xfe, c, h, r, n])
        put(bytes(12))
        put(b'\xa1' * 3, 0x4489)
        put(field + crc(b'\xa1' * 3 + field) + b'\x4e' * 22 + bytes(12))
        put(b'\xa1' * 3, 0x4489)
        field = b'\xfb' + data
        put(field + crc(b'\xa1' * 3 + field) + b'\x4e' * (54 if len(sectors) == 16 else 30))
    if len(cells) > length * 16:
        sys.exit('the track is too long')
    put(b'\x4e' * (length - len(cells) // 16))
    return bytes(sum(cells[i + k] << k for k in range(8)) for i in range(0, len(cells), 8))


def write_hfe(tracks):
    sides = {(c, h): mfm(sectors) for c, h, sectors in tracks}
    cylinders = max(t[0] for t in tracks) + 1
    size = 2 * max(len(s) for s in sides.values())
    blocks = -(-size // 512)
    head = struct.pack('<8sBBBBHHBBH', b'HXCPICFE', 0, cylinders, 2, 0, 250, 0, 7, 1, 1).ljust(512, b'\xff')
    table = b''.join(struct.pack('<HH', 2 + c * blocks, size) for c in range(cylinders)).ljust(512, b'\xff')
    out = head + table
    for c in range(cylinders):
        a, b = (sides[(c, h)].ljust(blocks * 256, b'\xff') for h in (0, 1))
        for i in range(0, blocks * 256, 256):
            out += a[i:i + 256] + b[i:i + 256]
    return out


def file_system(files, size):
    """Contents of the tracks after the system. Each entry of the directory has 32 KB"""
    data = bytearray(b'\xe5' * size)
    block = DIRECTORY
    entry = 0
    for path in files:
        name, _, extension = os.path.basename(path).upper().partition('.')
        with open(path, 'rb') as f:
            body = f.read()
        body += b'\x1a' * (-len(body) % 128)
        for start in range(0, max(len(body), 1), 16 * BLOCK):
            part = body[start:start + 16 * BLOCK]
            count = -(-len(part) // BLOCK)
            if (block + count) * BLOCK > size or entry == DIRECTORY * BLOCK // 32:
                sys.exit('the disk is full')
            records = len(part) // 128
            extent = start // 16384 + (records > 128)
            blocks = bytes(range(block, block + count)).ljust(16, b'\0')
            data[entry * 32:entry * 32 + 32] = (b'\0' + name.ljust(8)[:8].encode() + extension.ljust(3)[:3].encode() +
                bytes([extent & 31, 0, extent >> 5, records - 128 if records > 128 else records]) + blocks)
            data[block * BLOCK:block * BLOCK + len(part)] = part
            block += count
            entry += 1
    return data


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    with open(sys.argv[1], 'rb') as f:
        tracks = read_edsk(f.read())
    data = file_system(sys.argv[3:], (len(tracks) - SYSTEM) * TRACK)
    out = tracks[:SYSTEM]
    for i, (c, h, sectors) in enumerate(tracks[SYSTEM:]):
        if len(sectors) != 10 or any(s[3] != 2 for s in sectors):
            sys.exit('the disk of the system has another format')
        out.append((c, h, [(*s[:4], bytes(data[i * TRACK + (s[2] - 1) * 512:][:512])) for s in sectors]))
    with open(sys.argv[2], 'wb') as f:
        f.write(write_hfe(out) if sys.argv[2].lower().endswith('.hfe') else write_edsk(out))


if __name__ == '__main__':
    main()
