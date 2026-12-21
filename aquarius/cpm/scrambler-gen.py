#!/usr/bin/python3

import sys, getopt, os

def getsymbols(f, size):
	data = f.read(size)
	for i in range(0, size, 14):
		sname = str(data[i: i + 8].strip(b'\x00'), 'ASCII')
		stype = int.from_bytes(data[i + 8: i + 10], byteorder='big')
		saddr = int.from_bytes(data[i + 10: i + 14], byteorder='big')
		yield (sname, stype, saddr)

showsymbols = False
showrelocinfo = True

if len(sys.argv) < 2:
	print("Usage: scrambler-gen.py str")
	exit(255)

header = bytearray([0, 0, 0, 0, 0, 156, 0, 176, 0, 108, 0, 100, 0, 168, 0, 112])
str = sys.argv[1]

data = bytearray(os.urandom(10))
filledbytes = min(len(str), 9)
data[0: filledbytes] = bytes(str, 'ascii')[0: filledbytes]

a = 674
for i in range(3, 9):
	a += data[i]

if len(sys.argv) < 3:
	data[9] = (256 - (a % 256)) % 256
else:
	data[9] = int(sys.argv[2]) & 255


a += data[9] + 112
scramble = (112 ^ (a % 256))

header[0:5] = data[0:5]
header[6] = data[5]
header[8] = data[6]
header[10] = data[7]
header[12] = data[8]
header[14] = data[9]

for i in range(0, len(header), 4):
	print("dc.b		%s" % ','.join('${:x}'.format(u) for u in header[i: i + 4]))

if scramble != 0:
	print("#Scramble code\t$%02x (%d)" % (scramble, scramble))
