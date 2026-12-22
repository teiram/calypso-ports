#!/usr/bin/env python3
"""Quick Disks for the Sharp MZ-700, MZ-800 and MZ-1500: 81920 bytes, the bytes of the track of one side.

  mkqd.py disk.qd [files.mzf...]     disk with these files, the first one starts by itself
  mkqd.py -m disk.qd files.mzf...    the same, starting with a menu to choose the program
  mkqd.py -8 disk.qd files.mzf...    the same menu for the MZ-800
  mkqd.py -l disk.qd                 directory
  mkqd.py -x folder disk.qd          extracts the files as MZF
  mkqd.py -c old.qdf disk.qd         converts an image of an emulator (QDF)
"""
import argparse
import os

SIZE = 81920
SYNC = 0x16
MARK = 0xA5
FIRST = 4796            # number of blocks, the head needs time to get there
GAP_FIRST = 2794        # 220 ms
GAP = 254               # 20 ms

# Routines to find and load a file, in the ROM of the MZ-1E14, 9Z-503M, and of the MZ-1500, 9Z-502M
MZ1E14 = 0xEBD1, 0xEC0C, 0xED08, 0xEB6F
MZ1500 = 0xEF7A, 0xEFB5, 0xF318, 0xEF18
# In the one of the MZ-800: is the drive ready, and the QL command after it asks for the name
MZ800 = 0xEF27, 0xEEAF


def crc16(data):
    crc = 0
    for x in data:
        crc ^= x
        for _ in range(8):
            crc = crc >> 1 ^ (0xA001 if crc & 1 else 0)
    return crc.to_bytes(2, 'little')


def make(files):
    """files: list of (header of 64 bytes, data)"""
    image = bytearray(SIZE)
    at = FIRST

    def put(data):
        nonlocal at
        data = bytes([MARK]) + data
        data = bytes([SYNC] * 10) + data + crc16(data) + bytes([SYNC] * 7)
        if at + len(data) > SIZE - 200:
            raise SystemExit('disk full')
        image[at:at + len(data)] = data
        at += len(data)

    put(bytes([len(files) * 2]))
    at += GAP_FIRST
    for header, data in files:
        put(b'\0' + len(header).to_bytes(2, 'little') + header)
        at += GAP
        put(b'\5' + len(data).to_bytes(2, 'little') + data)
        at += GAP
    return bytes(image), SIZE - at


def blocks(image, check=True):
    """Blocks after the first one: (flag, data)"""
    i = 0
    count = None
    while count is None or count:
        i = image.find(bytes([SYNC, SYNC]), i)
        if i < 0:
            raise SystemExit('not formatted, or %s blocks missing' % count)
        while image[i:i + 1] == bytes([SYNC]):
            i += 1
        if image[i] != MARK:
            continue
        size = 2 if count is None else 4 + int.from_bytes(image[i + 2:i + 4], 'little')
        data = image[i:i + size]
        if check and crc16(data) != image[i + size:i + size + 2]:
            raise SystemExit('wrong CRC at byte %d' % i)
        i += size + 2
        if count is None:
            count = data[1]
        else:
            count -= 1
            yield data[1], data[4:]


def read(image, check=True):
    files = []
    for flag, data in blocks(image, check):
        if flag & 1:
            files[-1] = (files[-1][0], data)
        else:
            files.append((data, b''))
    return files


def from_mzf(data):
    # type and name, two bytes more in the disk, size, load, start and the first of the comment
    size = int.from_bytes(data[18:20], 'little')
    return data[:18] + b'\0\0' + data[18:24] + data[24:62], data[128:128 + size]


def to_mzf(header, data):
    return (header[:18] + header[20:26] + header[26:64]).ljust(128, b'\0') + data


def menu(files, mz800=False):
    """Program that shows the names and loads one of them, with the ROM of the drive"""
    load = 0x1200
    title = b'QUICK DISK\r'
    names = [h[1:18].split(b'\r')[0].ljust(1) + b'\r' for h, d in files]
    table = b''.join(n.ljust(18, b'\r') for n in names)

    def code(title_at, table_at):
        w = lambda x: x.to_bytes(2, 'little')

        def find(iofrs, qdrck, hdpcl, filesh):
            # new line, find and load it
            return b'\xcd' + w(iofrs) + b'\xcd' + w(qdrck) + b'\xcd' + w(hdpcl) + b'\xcd\x09\x00\xc3' + w(filesh)

        # QL starts the program in the mode of the switch
        load_it = b'\xcd' + w(MZ800[0]) + b'\xc3' + w(MZ800[1]) if mz800 else b''.join((
            b'\x3a\x02\xe8\xfe\x10\x28\x0f',          # which ROM: LD A,(E802), CP 10, JR Z
            find(*MZ1E14), find(*MZ1500)))

        return b''.join((
            b'\x31\xf0\x10',                          # LD SP,10F0
            b'\x3e\x08\xd3\xce' if mz800 else b'',   # OUT (CE),8: the screen of the MZ-700
            b'\x3e\xc6\xcd\xdc\x0d',                  # clear the screen
            b'\x11' + w(title_at) + b'\xdf',          # title
            b'\xcd\x09\x00\xcd\x09\x00',              # two new lines
            b'\x21' + w(table_at),                    # LD HL,table
            b'\x06' + bytes([len(files)]),            # LD B,files
            b'\x0e\x41',                              # LD C,'A'
            b'\xc5\xe5\x79\xcd\x12\x00',              # loop: PUSH BC,HL, letter
            b'\x3e\x20\xcd\x12\x00',                  # space
            b'\xd1\xd5\xdf\xcd\x09\x00',              # POP DE, PUSH DE, name, new line
            b'\xe1\x11\x12\x00\x19\xc1\x0c\x10\xe6',  # next one, DJNZ loop
            b'\xcd\x1b\x00\xd6\x41\xfe' + bytes([len(files)]) + b'\x30\xf7',  # key
            b'\x21' + w(table_at) + b'\x11\x12\x00\xb7\x28\x04\x47\x19\x10\xfd',  # its name
            b'\x11\xa3\x11\x01\x12\x00\xed\xb0',      # to the buffer of the monitor
            load_it))

    size = len(code(0, 0))
    data = code(load + size, load + size + len(title)) + title + table
    header = b'\x01MENU\r'.ljust(18, b'\r') + b'\0\0' + b''.join(x.to_bytes(2, 'little') for x in (len(data), load, load))
    return header.ljust(64, b'\0'), data


def show(files, free):
    for header, data in files:
        name = header[1:18].split(b'\r')[0].decode('latin1')
        load, start = (int.from_bytes(header[i:i + 2], 'little') for i in (22, 24))
        print('%02X %-17s %5d bytes, load %04X, start %04X' % (header[0], name, len(data), load, start))
    if free is not None:
        print('%d bytes free' % free)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('-m', '--menu', action='store_true')
    p.add_argument('-8', '--mz800', action='store_true')
    p.add_argument('-l', '--list', action='store_true')
    p.add_argument('-x', '--extract', metavar='FOLDER')
    p.add_argument('-c', '--convert', metavar='QDF')
    p.add_argument('disk')
    p.add_argument('files', nargs='*')
    a = p.parse_args()

    if a.list or a.extract:
        files = read(open(a.disk, 'rb').read())
        show(files, None)
        if a.extract:
            os.makedirs(a.extract, exist_ok=True)
            for header, data in files:
                name = header[1:18].split(b'\r')[0].decode('latin1').strip().replace('/', '_')
                open(os.path.join(a.extract, name + '.mzf'), 'wb').write(to_mzf(header, data))
        return
    if a.convert:
        # these images have the letters CRC in the place of the CRC
        files = read(open(a.convert, 'rb').read(), False)
    else:
        files = [from_mzf(open(f, 'rb').read()) for f in a.files]
    if a.menu or a.mz800:
        files.insert(0, menu(files, a.mz800))
    image, free = make(files)
    open(a.disk, 'wb').write(image)
    show(files, free)


if __name__ == '__main__':
    main()
