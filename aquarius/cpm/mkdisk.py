#!/usr/bin/env python3
"""Disk images for the CP/M cartridge of the Aquarius: 400 KB, 40 tracks, 2 sides, 10 x 512.

  mkdisk.py new.dsk [files...]             new disk with these files
  mkdisk.py -o old.bin new.dsk             converts a disk of the simulator (280 KB)
  mkdisk.py -l disk                        directory
  mkdisk.py -x folder disk                 extracts the files

The system goes in the first tracks, from build/boottracks.bin or the file given with -b.
"""
import argparse
import os

RECORD = 128


class Format:
    def __init__(self, size, offset, block, blocks, entries):
        self.size, self.offset, self.block, self.blocks, self.entries = size, offset, block, blocks, entries


NEW = Format(409600, 10240, 2048, 195, 128)
OLD = Format(286720, 8192, 1024, 243, 64)


def read_files(image, fmt):
    """{(user, name): data}"""
    parts = {}
    for i in range(fmt.entries):
        e = image[fmt.offset + i * 32:][:32]
        if e[0] > 15:
            continue
        name = bytes(c & 127 for c in e[1:12]).decode('ascii')
        extent = (e[14] & 63) * 32 + (e[12] & 31)
        first = extent - extent % (fmt.block * 16 // 16384)
        records = (extent - first) * 128 + e[15]
        data = b''.join(image[fmt.offset + b * fmt.block:][:fmt.block] for b in e[16:32] if b)
        parts.setdefault((e[0], name), []).append((first, data[:records * RECORD]))
    files = {}
    for key, extents in parts.items():
        data = b''
        for first, part in sorted(extents):
            data = data.ljust(first * 16384, b'\0') + part
        files[key] = data
    return files


def make(files, boot):
    fmt = NEW
    image = bytearray(b'\xe5' * fmt.size)
    if len(boot) > fmt.offset:
        raise SystemExit('the system does not fit')
    image[:fmt.offset] = boot.ljust(fmt.offset, b'\0')
    block = fmt.entries * 32 // fmt.block
    entry = 0
    span = fmt.block * 16
    for (user, name), data in files.items():
        for start in range(0, max(len(data), 1), span):
            part = data[start:start + span]
            count = -(-len(part) // fmt.block)
            records = -(-len(part) // RECORD)
            if entry == fmt.entries or block + count > fmt.blocks:
                raise SystemExit('disk full')
            extent = start // 16384 + max(records - 1, 0) // 128
            last = records - max(records - 1, 0) // 128 * 128
            e = bytes([user]) + name.encode('ascii') + bytes([extent & 31, 0, extent >> 5, last])
            e += bytes(range(block, block + count)).ljust(16, b'\0')
            at = fmt.offset + entry * 32
            image[at:at + 32] = e
            at = fmt.offset + block * fmt.block
            image[at:at + count * fmt.block] = part.ljust(count * fmt.block, b'\x1a')
            block += count
            entry += 1
    return bytes(image)


def cpm_name(path):
    base, _, ext = os.path.basename(path).upper().partition('.')
    return base[:8].ljust(8) + ext[:3].ljust(3)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('-o', '--old', help='disk of the simulator to convert')
    p.add_argument('-b', '--boot', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), 'build/boottracks.bin'))
    p.add_argument('-l', '--list', action='store_true')
    p.add_argument('-x', '--extract', metavar='FOLDER')
    p.add_argument('disk')
    p.add_argument('files', nargs='*')
    a = p.parse_args()
    if a.list or a.extract:
        image = open(a.disk, 'rb').read()
        for (user, name), data in read_files(image, OLD if len(image) == OLD.size else NEW).items():
            print('%d: %s.%s %7d' % (user, name[:8], name[8:], len(data)))
            if a.extract:
                os.makedirs(a.extract, exist_ok=True)
                out = '%s.%s' % (name[:8].strip(), name[8:].strip())
                open(os.path.join(a.extract, out.replace('/', '_')), 'wb').write(data)
        return
    files = read_files(open(a.old, 'rb').read(), OLD) if a.old else {}
    for f in a.files:
        files[(0, cpm_name(f))] = open(f, 'rb').read()
    open(a.disk, 'wb').write(make(files, open(a.boot, 'rb').read()))


if __name__ == '__main__':
    main()
