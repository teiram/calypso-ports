#!/usr/bin/env python3
"""Makes AUTO RUN.mzf, the program that BASIC MZ-5Z008 starts when it finds it in the disk.

  autorun.py output.mzf

It defines the function keys and has the text below, one PRINT for each line. A " in it is
printed with Q$.
"""
import sys

TEXT = '''\
QUICK DISK BASIC

DIR (F5)       FILES IN THE DISK
SAVE "NAME"    SAVE THE PROGRAM
LOAD "NAME"    LOAD A PROGRAM
RUN "NAME"     LOAD AND START IT

TO REMOVE FILES USE DELETE, A PROGRAM
IN THE DISK TOOLS.QD.

THIS TEXT IS A PROGRAM: AUTO RUN.
BASIC STARTS THE PROGRAM WITH THAT NAME
WHEN IT FINDS ONE IN THE DISK.

FOR YOUR OWN, REMOVE THIS ONE AND THEN:
SAVE "AUTO RUN"

WITHOUT AN AUTO RUN, BASIC STARTS WITH
FILE NOT FOUND ERROR. THIS IS NORMAL.
'''

# The function keys of the AUTO RUN of Sharp. RUN has a CR at the end.
KEYS = ('RUN   ', 'LIST ', 'AUTO ', 'RENUM ', 'DIR ', 'CHR$(', 'DEF KEY(', 'CONT', 'SAVE  ', 'LOAD  ')

PRINT, CLS, NEW, EQUAL, CHR = b'\x8f', b'\x9b', b'\x9f', b'\xf4', b'\xff\xa0'
DEFKEY, PLUS = b'\xc7 \xb2', b'\xf7'


def number(n):
    """A constant: exponent and 32 bits, the first one is not kept"""
    e = n.bit_length()
    return b'\x15' + bytes([128 + e]) + ((n << 32 - e) & 0x7FFFFFFF).to_bytes(4, 'big')


def main():
    lines = []
    for i, key in enumerate(KEYS):
        lines.append(DEFKEY + b'(' + number(i + 1) + b')' + EQUAL + b'"' + key.encode('ascii') + b'"')
    lines[0] += PLUS + CHR + b'(' + number(13) + b')'
    lines += [CLS, b'Q$' + EQUAL + CHR + b'(' + number(34) + b')']
    for text in TEXT.splitlines():
        parts = [b'"' + p.encode('ascii') + b'"' if p else b'' for p in text.split('"')]
        body = parts[0]
        for p in parts[1:]:
            body += (b';' if body else b'') + b'Q$' + (b';' + p if p else b'')
        lines.append(PRINT + b' ' + body if body else PRINT)
    lines.append(NEW)               # the memory is free for the user
    data = b''
    for i, body in enumerate(lines):
        data += (len(body) + 5).to_bytes(2, 'little') + (10 * i + 10).to_bytes(2, 'little') + body + b'\0'
    data += b'\0\0'
    header = b'\x02AUTO RUN\r'.ljust(18) + len(data).to_bytes(2, 'little')
    open(sys.argv[1], 'wb').write(header.ljust(128, b'\0') + data)


if __name__ == '__main__':
    main()
