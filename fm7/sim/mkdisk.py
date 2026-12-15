# Makes a D77 whose boot sector tests the floppy controller: reads the 32 sectors of track 1
# and checks their sum, writes one back inverted, reads it again and compares.
# Screen green: passed; red: failed. Usage: mkdisk.py out.d77 [drive]
import sys, struct
drive = int(sys.argv[2]) if len(sys.argv) > 2 else 0
def sect(t, s, r): return bytes((i * 7 + r * 13 + s * 31 + t) & 255 for i in range(256))
total = sum(sum(sect(1, s, r)) for s in (0, 1) for r in range(1, 17)) & 0xffff
code = bytearray(); lab = {}; fix = []
def b(*x): code.extend(x)
def L(n): lab[n] = len(code)
def br(op, n): b(op, 0); fix.append((len(code) - 1, n, 1))
def lbr(op, n): b(op, 0, 0); fix.append((len(code) - 2, n, 2))
def ext(op, a): b(op, a >> 8, a & 255)
b(0x1a, 0x50)                                   # ORCC
b(0x86, 0x80 | drive); ext(0xb7, 0xfd1d)        # motor, drive
b(0x86, 1); ext(0xb7, 0xfd1b)                   # seek track 1
b(0x86, 0x1c); ext(0xb7, 0xfd18); lbr(0x17, 'idle')
b(0x10, 0x8e, 0, 0)                             # LDY #0: sum
b(0xc6, 0); ext(0xf7, 0x3000)                   # side
L('side'); ext(0xb6, 0x3000); ext(0xb7, 0xfd1c)
b(0xc6, 1); ext(0xf7, 0x3001)                   # sector
L('sec'); lbr(0x17, 'read'); lbr(0x10 and 0x17, 'sum')
ext(0xb6, 0x3001); b(0x4c); ext(0xb7, 0x3001); b(0x81, 17); br(0x26, 'sec')
ext(0xb6, 0x3000); b(0x4c); ext(0xb7, 0x3000); b(0x81, 2); br(0x26, 'side')
b(0x10, 0x8c, total >> 8, total & 255)          # CMPY
b(0x10); lbr(0x26, 'fail')
# invert the last sector and write it to side 1 sector 5
b(0x8e, 0x20, 0); L('inv'); b(0x63, 0x80); b(0x8c, 0x21, 0); br(0x26, 'inv')
b(0x86, 5); ext(0xb7, 0x3001); ext(0xb7, 0xfd1a)
b(0x8e, 0x20, 0); b(0x86, 0xa0); ext(0xb7, 0xfd18)
L('w'); ext(0xb6, 0xfd1f); br(0x2a, 'w1'); b(0xe6, 0x80); ext(0xf7, 0xfd1b); br(0x20, 'w')
L('w1'); b(0x85, 0x40); br(0x27, 'w')
ext(0xb6, 0xfd18); b(0x84, 0x7c); b(0x10); lbr(0x26, 'fail')
# read another one, then this one, and compare: ~sect(1,1,16)
b(0x86, 7); ext(0xb7, 0x3001); lbr(0x17, 'read'); b(0x86, 5); ext(0xb7, 0x3001); lbr(0x17, 'read')
b(0x8e, 0x20, 0); b(0xc6, sect(1, 1, 16)[0] ^ 255)
L('c'); b(0xe1, 0x80); b(0x10); lbr(0x26, 'fail'); b(0xc0, 7); b(0x8c, 0x21, 0); br(0x26, 'c')
b(0x86, 4); L('show'); ext(0xb7, 0xfd38); L('end'); br(0x20, 'end')
L('fail'); b(0x86, 2); br(0x20, 'show')
L('idle'); b(0x8e, 0, 0); L('i0'); b(0x30, 1); b(0x8c, 0, 40); br(0x26, 'i0')
L('i1'); ext(0xb6, 0xfd18); b(0x85, 1); br(0x26, 'i1'); b(0x39)
L('read'); ext(0xb6, 0x3001); ext(0xb7, 0xfd1a); b(0x8e, 0x20, 0); b(0x86, 0x80); ext(0xb7, 0xfd18)
L('r'); ext(0xb6, 0xfd1f); br(0x2a, 'r1'); ext(0xf6, 0xfd1b); b(0xe7, 0x80); br(0x20, 'r')
L('r1'); b(0x85, 0x40); br(0x27, 'r'); ext(0xb6, 0xfd18); b(0x39)
L('sum'); b(0x8e, 0x20, 0); L('s1'); b(0xe6, 0x80); b(0x4f, 0x31, 0xa5)  # CLRA; LEAY B,Y is signed
b(0xc5, 0x80); br(0x27, 's2'); b(0x31, 0xa9, 1, 0)
L('s2'); b(0x8c, 0x21, 0); br(0x26, 's1'); b(0x39)
for o, n, k in fix:
    d = lab[n] - (o + k)
    if k == 1: assert -128 <= d < 128, n; code[o] = d & 255
    else: code[o:o + 2] = struct.pack('>h', d)
assert len(code) <= 256, len(code)
boot = bytes(code).ljust(256, b'\0')
hdr = bytearray(0x2b0); hdr[:8] = b'FDCTEST\0'; body = bytearray()
for t in range(40):
    for s in (0, 1):
        struct.pack_into('<I', hdr, 0x20 + 4 * (t * 2 + s), 0x2b0 + len(body))
        for r in range(1, 17):
            d = boot if (t, s, r) == (0, 0, 1) else sect(t, s, r)
            body += struct.pack('<BBBBHBBB5sH', t, s, r, 1, 16, 0, 0, 0, b'', 256) + d
struct.pack_into('<I', hdr, 0x1c, len(hdr) + len(body))
open(sys.argv[1], 'wb').write(hdr + body)
print('code', len(code), 'sum %04x' % total)
