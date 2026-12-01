#!/usr/bin/env python3
"""Co-simulate the second drive: boot CP/M from drive 1, then use the resident
disk core (ED3Ch) on drive 2 (C = 82h): read, write, read back, verify, and
switch back to drive 1. Images are in-memory copies; files are never written.

  python3 run_drive2.py --disk A.NSI --disk2 B.NSI [--boot-ms 14000]
"""
import argparse
import sys

import model

ap = argparse.ArgumentParser()
ap.add_argument('--disk', required=True)
ap.add_argument('--disk2', required=True)
ap.add_argument('--boot-ms', type=float, default=14000)
args = ap.parse_args()

a_img = open(args.disk, 'rb').read()
b_img = open(args.disk2, 'rb').read()
s = model.Sys(a_img, b_img, boot=model.patch_enter(model.BOOT))
while s.ms() < args.boot_ms:
    s.step_cpu()
print('booted: t=%.0f ms PC=%04X' % (s.ms(), s.cpu.PC))

TRAP, STACK = 0x3FF0, 0x3FE0


def call_disk(op, drive, cyl, sec, buf, count=1, limit_ms=3000):
    c = s.cpu
    s.wr(TRAP, 0x18)
    s.wr(TRAP + 1, 0xFE)                     # JR $
    c.SP = STACK
    c.push(TRAP)
    c.A, c.B, c.C, c.D, c.E = count, cyl, 0x80 | drive, sec, op
    c.H, c.L = buf >> 8, buf & 0xFF
    c.PC = 0xED3C
    t0 = s.ms()
    err = None
    while s.ms() - t0 < limit_ms:
        s.step_cpu()
        if c.PC == 0xEE0E and err is None:
            err = c.A
        if c.PC == TRAP:
            return err, s.ms() - t0
    return 'TIMEOUT', s.ms() - t0


def mem(addr, n):
    return bytes(s.rd(addr + i) for i in range(n))


fails = 0


def check(cond, msg):
    global fails
    print(('  ok   ' if cond else '  FAIL ') + msg)
    fails += 0 if cond else 1


def sector(img, cyl, sec):
    off = (cyl * 10 + sec) * 512
    return bytes(img[off:off + 512])


# read an existing sector of drive 2
err, ms = call_disk(1, 2, 3, 4, 0x5000)
print('read  B: cyl3 sec4: err=%s %.1f ms' % (err, ms))
check(err == 0 and mem(0x5000, 512) == sector(b_img, 3, 4), 'drive 2 read returns its own image')

# write a pattern to drive 2, read it back, verify
pat = bytes((i * 11 + 0x3C) & 0xFF for i in range(512))
for i, b in enumerate(pat):
    s.wr(0x4000 + i, b)
err, ms = call_disk(0, 2, 12, 7, 0x4000)
print('write B: cyl12 sec7: err=%s %.1f ms  commits=%s' % (err, ms, [(c[2], c[3], c[6]) for c in s.commits]))
check(err == 0, 'drive 2 write returns no error')
check(sector(s.disks[1], 12, 7) == pat, 'drive 2 image holds the written sector')
changed_b = [i // 512 for i in range(0, len(b_img), 512) if s.disks[1][i:i + 512] != b_img[i:i + 512]]
check(changed_b == [127], 'only that sector of drive 2 changed (changed: %s)' % changed_b)
check(bytes(s.disks[0]) == a_img, 'drive 1 image untouched')
err, ms = call_disk(1, 2, 12, 7, 0x6000)
check(err == 0 and mem(0x6000, 512) == pat, 'drive 2 read-back matches')
err, ms = call_disk(2, 2, 12, 7, 0x4000)
check(err == 0, 'drive 2 verify passes')

# back to drive 1, then drive 2 again
err, ms = call_disk(1, 1, 2, 8, 0x6000)
print('read  A: cyl2 sec8: err=%s %.1f ms' % (err, ms))
check(err == 0 and mem(0x6000, 512) == sector(a_img, 2, 8), 'drive 1 read after using drive 2')
err, ms = call_disk(1, 2, 12, 7, 0x6000)
check(err == 0 and mem(0x6000, 512) == pat, 'drive 2 read after switching back')

print('watchdog hits: %d' % s.wd_hits)
check(s.wd_hits == 0, 'no WAIT watchdog')
print('RESULT: %s' % ('PASS' if fails == 0 else '%d FAIL' % fails))
sys.exit(1 if fails else 0)
