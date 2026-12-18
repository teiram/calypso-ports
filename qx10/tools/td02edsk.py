#!/usr/bin/env python3
"""Converts TeleDisk images (.td0) to EDSK (.dsk), the format that the core reads.
Use: td02edsk.py image.td0 [image.dsk]"""
import sys

from imd2edsk import write_edsk

# LZSS with adaptive Huffman codes, the algorithm of LZHUF
N, F, THRESHOLD = 4096, 60, 2
N_CHAR = 256 - THRESHOLD + F
T = N_CHAR * 2 - 1
R = T - 1
MAX_FREQ = 0x8000


def expand(data):
    bits = ''.join(format(b, '08b') for b in data)
    pos = 0
    freq = [0] * (T + 1)
    prnt = [0] * (T + N_CHAR)
    son = [0] * T
    for i in range(N_CHAR):
        freq[i] = 1
        son[i] = i + T
        prnt[i + T] = i
    i, j = 0, N_CHAR
    while j <= R:
        freq[j] = freq[i] + freq[i + 1]
        son[j] = i
        prnt[i] = prnt[i + 1] = j
        i += 2
        j += 1
    freq[T] = 0xffff
    prnt[R] = 0

    def rebuild():
        j = 0
        for i in range(T):
            if son[i] >= T:
                freq[j] = (freq[i] + 1) // 2
                son[j] = son[i]
                j += 1
        i = 0
        for j in range(N_CHAR, T):
            f = freq[i] + freq[i + 1]
            k = j - 1
            while f < freq[k]:
                k -= 1
            k += 1
            freq[k + 1:j + 1] = freq[k:j]
            freq[k] = f
            son[k + 1:j + 1] = son[k:j]
            son[k] = i
            i += 2
        for i in range(T):
            k = son[i]
            prnt[k] = i
            if k < T:
                prnt[k + 1] = i

    def update(c):
        if freq[R] == MAX_FREQ:
            rebuild()
        c = prnt[c + T]
        while True:
            freq[c] += 1
            k = freq[c]
            n = c + 1
            if k > freq[n]:
                while k > freq[n + 1]:
                    n += 1
                freq[c], freq[n] = freq[n], k
                i, j = son[c], son[n]
                prnt[i] = n
                if i < T:
                    prnt[i + 1] = n
                son[n] = i
                prnt[j] = c
                if j < T:
                    prnt[j + 1] = c
                son[c] = j
                c = n
            c = prnt[c]
            if c == 0:
                break

    # the upper 6 bits of a position have codes of 3 to 8 bits
    codes = {}
    code = 0
    value = 0
    for length, count in ((3, 1), (4, 3), (5, 8), (6, 12), (7, 24), (8, 16)):
        for _ in range(count):
            codes[format(code >> (8 - length), '0%db' % length)] = value
            code += 1 << (8 - length)
            value += 1

    text = bytearray(b' ' * N)
    r = N - F
    out = bytearray()
    end = len(bits)
    while pos < end:
        c = son[R]
        while c < T and pos < end:
            c = son[c + (bits[pos] == '1')]
            pos += 1
        if c < T:
            break
        c -= T
        update(c)
        if c < 256:
            out.append(c)
            text[r] = c
            r = (r + 1) % N
        else:
            length = 3
            while length < 9 and bits[pos:pos + length] not in codes:
                length += 1
            if pos + length + 6 > end or length == 9:
                break
            place = codes[bits[pos:pos + length]] << 6 | int(bits[pos + length:pos + length + 6], 2)
            pos += length + 6
            i = (r - place - 1) % N
            for k in range(c - 255 + THRESHOLD):
                c = text[(i + k) % N]
                out.append(c)
                text[r] = c
                r = (r + 1) % N
    return bytes(out)


def sector_data(data, size):
    kind = data[0]
    data = data[1:]
    if kind == 0:
        return data[:size].ljust(size, b'\0')
    out = bytearray()
    pos = 0
    while len(out) < size and pos < len(data):
        if kind == 1:
            out += data[pos + 2:pos + 4] * int.from_bytes(data[pos:pos + 2], 'little')
            pos += 4
        elif data[pos] == 0:
            out += data[pos + 2:pos + 2 + data[pos + 1]]
            pos += 2 + data[pos + 1]
        else:
            length = data[pos] * 2
            out += data[pos + 2:pos + 2 + length] * data[pos + 1]
            pos += 2 + length
    return bytes(out[:size]).ljust(size, b'\0')


def read_td0(data):
    if data[:2] not in (b'TD', b'td'):
        sys.exit('not a TeleDisk image')
    body = data[12:] if data[:2] == b'TD' else expand(data[12:])
    pos = 0
    if data[7] & 0x80:  # comment
        pos = 10 + int.from_bytes(body[2:4], 'little')
    tracks = {}
    while pos < len(body) and body[pos] != 0xff:
        count, cyl, head = body[pos:pos + 3]
        pos += 4
        sectors = []
        for _ in range(count):
            c, h, r, n, flags = body[pos:pos + 5]
            pos += 6
            size = 128 << (n & 7)
            content = bytes(size)
            if not flags & 0x30:
                length = int.from_bytes(body[pos:pos + 2], 'little')
                content = sector_data(body[pos + 2:pos + 2 + length], size)
                pos += 2 + length
            if flags & 0x40 or any(s[2] == r for s in sectors):
                continue  # without an address mark, or repeated
            error = 0x20 if flags & 0x02 else 0
            sectors.append((c, h, r, n, error, error | (0x40 if flags & 0x04 else 0), content))
        tracks[(cyl, head & 1)] = sectors
    return tracks


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    source = sys.argv[1]
    target = sys.argv[2] if len(sys.argv) > 2 else source.rsplit('.', 1)[0] + '.dsk'
    with open(source, 'rb') as f:
        image = write_edsk(read_td0(f.read()))
    with open(target, 'wb') as f:
        f.write(image)
