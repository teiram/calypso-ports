#!/usr/bin/env python3
"""Co-simulate CP/M disk WRITES against the RTL write path (model.Sys).

Boots CPMBASIC with the genuine PROM + 8035 firmware (ENTER emulated),
waits until CP/M is idle, then calls the resident disk core ED3Ch directly:

    A = sector count, B = cylinder, C = 80h|drive, D = sector,
    E = op (0 write, 1 read, 2 verify against memory), HL = buffer

for: a 1-sector write, read-back, verify, and a 3-sector consecutive write +
read-back. The image is an in-memory copy; the file on disk is never modified.

  python3 run_write.py [--disk FILE] [--boot-ms 14000]
"""
import argparse
import os
import sys

import model

HERE = os.path.dirname(os.path.abspath(__file__))

ap = argparse.ArgumentParser()
ap.add_argument('--disk', default=os.path.join(HERE, '..', '..', 'CPMBASIC.NSI'))
ap.add_argument('--boot-ms', type=float, default=14000)
args = ap.parse_args()

orig = open(args.disk, 'rb').read()
s = model.Sys(orig, boot=model.patch_enter(model.BOOT))
while s.ms() < args.boot_ms:
    s.step_cpu()
print('booted: t=%.0f ms PC=%04X' % (s.ms(), s.cpu.PC))

TRAP, STACK = 0x3FF0, 0x3FE0


def call_disk(op, cyl, sec, buf, count=1, limit_ms=3000):
    c = s.cpu
    s.wr(TRAP, 0x18); s.wr(TRAP + 1, 0xFE)          # JR $
    c.SP = STACK
    c.push(TRAP)
    c.A, c.B, c.C, c.D, c.E = count, cyl, 0x81, sec, op
    c.H, c.L = buf >> 8, buf & 0xFF
    c.PC = 0xED3C
    t0 = s.ms()
    err = None
    while s.ms() - t0 < limit_ms:
        s.step_cpu()
        if c.PC == 0xEE0E and err is None:
            err = c.A
        if c.PC == TRAP:
            break
    else:
        return 'TIMEOUT', s.ms() - t0
    return err, s.ms() - t0


def lba(cyl, sec):
    return cyl * 10 + sec


fails = 0
def check(cond, msg):
    global fails
    print(('  ok   ' if cond else '  FAIL ') + msg)
    if not cond:
        fails += 1

# 1-sector write / read / verify
CYL, SEC = 20, 3
pat = bytes((i * 7 + 0x5A) & 0xFF for i in range(512))
for i, b in enumerate(pat):
    s.wr(0x4000 + i, b)
n0 = len(s.commits)
err, ms = call_disk(0, CYL, SEC, 0x4000)
print('write  cyl%d sec%d: err=%s  %.1f ms  commits=%s' % (CYL, SEC, err, ms, s.commits[n0:]))
check(err == 0, 'write returns no error')
off = lba(CYL, SEC) * 512
check(bytes(s.disk[off:off + 512]) == pat, 'image sector %d holds the written data' % lba(CYL, SEC))
check(len(s.commits) - n0 == 1 and s.commits[-1][3] and s.commits[-1][4], 'one complete commit with a good check byte')
check(s.commits[-1][5] is not None and (s.commits[-1][5] & 0xF) == s.commits[-1][2],
      'address byte names the physical sector written')
changed = [i // 512 for i in range(0, len(orig), 512) if s.disk[i:i + 512] != orig[i:i + 512]]
check(changed == [lba(CYL, SEC)], 'no other sector changed (changed: %s)' % changed)

for i in range(512):
    s.wr(0x5000 + i, 0)
err, ms = call_disk(1, CYL, SEC, 0x5000)
print('read   cyl%d sec%d: err=%s  %.1f ms' % (CYL, SEC, err, ms))
check(err == 0 and bytes(s.rd(0x5000 + i) for i in range(512)) == pat, 'read-back matches')

err, ms = call_disk(2, CYL, SEC, 0x4000)
print('verify cyl%d sec%d: err=%s  %.1f ms' % (CYL, SEC, err, ms))
check(err == 0, 'verify passes')

# 3 consecutive sectors in one call
CYL2, SEC2 = 21, 5
pats = [bytes(((i * 3 + k * 0x41 + 1) & 0xFF) for i in range(512)) for k in range(3)]
for k in range(3):
    for i, b in enumerate(pats[k]):
        s.wr(0x4000 + k * 512 + i, b)
n0 = len(s.commits)
err, ms = call_disk(0, CYL2, SEC2, 0x4000, count=3)
print('write  cyl%d sec%d x3: err=%s  %.1f ms  commits=%s' % (CYL2, SEC2, err, ms,
      [(c[2], c[3], c[4]) for c in s.commits[n0:]]))
check(err == 0, '3-sector write returns no error')
for k in range(3):
    off = lba(CYL2, SEC2 + k) * 512
    check(bytes(s.disk[off:off + 512]) == pats[k], 'image sector %d written' % lba(CYL2, SEC2 + k))
err, ms = call_disk(1, CYL2, SEC2, 0x6000, count=3)
print('read   cyl%d sec%d x3: err=%s  %.1f ms' % (CYL2, SEC2, err, ms))
check(err == 0 and bytes(s.rd(0x6000 + i) for i in range(1536)) == b''.join(pats), '3-sector read-back matches')
print('watchdog hits: %d' % s.wd_hits)
check(s.wd_hits == 0, 'no WAIT watchdog')
print('RESULT: %s' % ('PASS' if fails == 0 else '%d FAIL' % fails))
sys.exit(1 if fails else 0)
