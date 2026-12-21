#!/usr/bin/env python3
"""Disks for the Quick Disk of the Aquarius: 81920 bytes, one side of 40 sectors.

  mkqd.py disk.qd                      empty disk
  mkqd.py -l disk.qd                   directory
  mkqd.py -x folder disk.qd            extracts the files, .BAS as in memory and .BIN
  mkqd.py -a file disk.qd [options]    adds a file (-n name, -t bas|bin, -s start, -e exec)
  mkqd.py -a game.caq [-2 second.caq] disk.qd    adds a BASIC program from a tape

Many games for tape are a short BASIC loader and an array with the machine code. With -2 the
two parts make one file, with the array in the place where the loader would put it.
"""
import argparse
import os
import sys

SIZE = 81920
SECTORS = 40
DATA = 1280
# Places of the blocks in a disk formatted by the DOS
FIRST, SECTOR1, STEP, TO_DATA = 4796, 7603, 1634, 49
SYNC = b'\x55\x7e'


def crc16(data):
    crc = 0
    for x in data:
        crc ^= x
        for _ in range(8):
            crc = crc >> 1 ^ (0xA001 if crc & 1 else 0)
    return crc.to_bytes(2, 'little')


def block(data):
    data = b'\xaa' + data
    return SYNC * 5 + data + crc16(data) + SYNC * 3


def blocks(image):
    """Contents of the blocks, in order"""
    i = 0
    first = True
    sector = True
    while True:
        i = image.find(SYNC, i)
        if i < 0:
            return
        while image[i:i + 2] == SYNC:
            i += 2
        if image[i:i + 1] != b'\xaa':
            continue
        size = 2 if first else 1 if sector else 14 + DATA
        data = image[i:i + 1 + size]
        if crc16(data) != image[i + 1 + size:i + 3 + size]:
            raise SystemExit('wrong CRC at byte %d' % i)
        yield data[1:]
        i += 3 + size
        sector = first or not sector
        first = False


def read(image):
    """(number of files, free sectors, {sector: contents})"""
    b = list(blocks(image))
    if len(b) < 1 + 2 * SECTORS:
        raise SystemExit('not formatted: %d blocks' % len(b))
    return b[0][0], b[0][1], {b[i][0]: b[i + 1] for i in range(1, 1 + 2 * SECTORS, 2)}


def write(files, free, sectors):
    image = bytearray(SIZE)

    def put(at, data):
        data = block(data)
        image[at:at + len(data)] = data

    put(FIRST, bytes([files, free]))
    for n in range(1, SECTORS + 1):
        at = SECTOR1 + (n - 1) * STEP
        put(at, bytes([n]))
        put(at + TO_DATA, sectors[n])
    return bytes(image)


def directory(sectors):
    """(name, type, size, start, exec, data) of each file"""
    for n in range(1, SECTORS + 1):
        s = sectors[n]
        if s[1] not in (1, 2):
            continue
        name = s[2:8].split(b'\0')[0].decode('latin1')
        size, start, execute = (int.from_bytes(s[i:i + 2], 'little') for i in (8, 10, 12))
        data = b''
        link = n
        while link and len(data) < size:
            data += sectors[link][14:]
            link = sectors[link][0]
        yield name, s[1], size, start, execute, data[:size]


def tape(data):
    """Name and contents of a CAQ file"""
    mark = b'\xff' * 12 + b'\0'
    i = data.index(mark) + len(mark)
    name, rest = data[i:i + 6], data[i + 6:]
    if name != b'#' * 6 and mark in rest[:len(mark) + 4]:
        rest = rest[rest.index(mark) + len(mark):]
    return name, rest


def program_size(program):
    """Size of a BASIC program, with the two zeros of the end"""
    i = 0
    while program[i] or program[i + 1]:
        i = program.index(b'\0', i + 4) + 1
    return i + 2


def join(loader, array):
    """One BASIC program from the loader and the array of a game"""
    # DIM A(n) of the loader, 4 bytes for each number
    i = loader.index(b'\x85')
    count = int(loader[loader.index(b'(', i) + 1:loader.index(b')', i)]) + 1
    # The loader uses two variables of 6 bytes before the array
    header = 0x3901 + program_size(loader) + 12
    code = header + 7
    pokes = ((14552, header & 255), (14553, header >> 8), (14340, code & 255), (14341, code >> 8))
    line = b'X\xb00:' + b''.join(b'\x94%d,%d:' % p for p in pokes) + b'X\xb0\xb5(0)\0'
    program = (0x3901 + 4 + len(line)).to_bytes(2, 'little') + (10).to_bytes(2, 'little') + line + b'\0\0'
    size = count * 4
    program = program.ljust(header - 0x3901, b'\0')
    if len(program) != header - 0x3901:
        raise SystemExit('the loader does not leave room')
    program += b'A\0' + (size + 3).to_bytes(2, 'little') + b'\1' + count.to_bytes(2, 'big')
    return program + array[:size].ljust(size, b'\0')


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('-l', '--list', action='store_true')
    p.add_argument('-x', '--extract', metavar='FOLDER')
    p.add_argument('-a', '--add', metavar='FILE')
    p.add_argument('-2', '--second', metavar='CAQ')
    p.add_argument('-n', '--name')
    p.add_argument('-t', '--type', choices=('bas', 'bin'), default='bas')
    p.add_argument('-s', '--start', type=lambda x: int(x, 16), default=0x3900)
    p.add_argument('-e', '--exec', type=lambda x: int(x, 16))
    p.add_argument('disk')
    a = p.parse_args()

    if not (a.list or a.extract or a.add):
        empty = {n: b'\0\0' + b'\xff' * (12 + DATA) for n in range(1, SECTORS + 1)}
        open(a.disk, 'wb').write(write(0, SECTORS, empty))
        return

    files, free, sectors = read(open(a.disk, 'rb').read())
    if a.add:
        data = open(a.add, 'rb').read()
        if a.add.lower().endswith('.caq'):
            data = tape(data)[1]
            data = data[:program_size(data)]
            if a.second:
                data = join(data, tape(open(a.second, 'rb').read())[1])
            data = b'\0' + data
        name = (a.name or os.path.basename(a.add).split('.')[0].lower())[:6].encode('latin1').ljust(6, b'\0')
        need = max(1, -(-len(data) // DATA))
        room = [n for n in sectors if sectors[n][0] == 0 and sectors[n][1] == 0 and sectors[n][2:8] == b'\xff' * 6]
        if len(room) < need or free < need:
            raise SystemExit('disk full')
        start = a.start if a.type == 'bin' else 0x3900
        execute = a.exec if a.exec is not None else start if a.type == 'bin' else 0x0402
        kind = 1 if a.type == 'bin' else 2
        head = name + b''.join(x.to_bytes(2, 'little') for x in (len(data), start, execute))
        for i in range(need):
            link = room[i + 1] if i + 1 < need else 0
            part = data[i * DATA:(i + 1) * DATA].ljust(DATA, b'\0')
            sectors[room[i]] = bytes([link, kind if i == 0 else 0xFF]) + head + part
        files += 1
        free -= need
        open(a.disk, 'wb').write(write(files, free, sectors))

    for name, kind, size, start, execute, data in directory(sectors):
        print('%-6s %s %5d bytes, start %04X, exec %04X' % (name, 'BAS' if kind == 2 else 'BIN', size, start, execute))
        if a.extract:
            os.makedirs(a.extract, exist_ok=True)
            open(os.path.join(a.extract, name.strip() + ('.BAS' if kind == 2 else '.BIN')), 'wb').write(data)
    print('%d files, %d bytes free' % (files, free * DATA))


if __name__ == '__main__':
    main()
