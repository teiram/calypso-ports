#!/usr/bin/env python3
"""Boot the genuine PROM + 8035 firmware against the RTL disk model (model.Sys)
with ENTER emulated at LOAD SYSTEM, and report every read sequence and every
loader exit through EE0Eh (A = error code; 0 is a normal exit):
  1 no serial data after OUT 82    3 address/verify mismatch    4 mark timeout

  python3 run_rtl.py [--secs N] [--disk FILE] [--ss-us 1149] [--fill-ms 15] [--raw-t0] [--seqs]

--raw-t0 feeds T0 the raw 2 ms hole instead of the sector pulse latch, which
reproduces the 8035 sector-count race (doc/disk_protocol_findings.md §23).
"""
import argparse
import os
from collections import Counter

import model

HERE = os.path.dirname(os.path.abspath(__file__))

ap = argparse.ArgumentParser()
ap.add_argument('--secs', type=float, default=20.0)
ap.add_argument('--disk', default=os.path.join(HERE, '..', '..', 'CPMBASIC.NSI'))
ap.add_argument('--ss-us', type=float, default=1149.0)
ap.add_argument('--fill-ms', type=float, default=15.0)
ap.add_argument('--raw-t0', action='store_true')
ap.add_argument('--seqs', action='store_true', help='print every read sequence')
ap.add_argument('--errs', type=int, default=40, help='max error lines to print')
args = ap.parse_args()

s = model.Sys(open(args.disk, 'rb').read(), boot=model.patch_enter(model.BOOT),
              stream_start_us=args.ss_us, fill_ms=args.fill_ms, t0_latch=not args.raw_t0)

errs = []
hits = Counter()
WATCH = {0xEE0E: 'exit', 0xEE00: 'ok', 0x815E: 'menu', 0xEE66: 'addr_rej'}
while s.ms() < args.secs * 1000.0:
    s.step_cpu()
    k = WATCH.get(s.cpu.PC)
    if k:
        hits[k] += 1
        if k == 'exit' and s.cpu.A:
            last = s.cur if s.cur is not None else (s.seq[-1] if s.seq else None)
            errs.append((s.ms(), s.cpu.A, s.trk[0], s.side, s.status2, s.mark, s.rd(0xFD78), last))

print('disk %s  SS=%.0fus fill=%.0fms  T0 %s  sim %.1f s' % (
    os.path.basename(args.disk), args.ss_us, args.fill_ms, 'raw' if args.raw_t0 else 'latch',
    s.ms() / 1000))
print('PC hits:', dict(hits))
print('read sequences: %d  watchdog hits: %d' % (len(s.seq), s.wd_hits))
c = Counter()
for r in s.seq:
    e = r.get('end_ptr', -1)
    c['completed' if e >= 548 else 'addr_rej' if e == 35 else 'pre_field' if 0 <= e < 35
      else 'mid_field' if e > 35 else 'rearm'] += 1
print('outcomes:', dict(c))
print('loader errors: %s' % dict(Counter(e[1] for e in errs)))
for t, A, trk, side, st2, mark, fd78, r in errs[:args.errs]:
    line = '  t=%9.2f err=%02X trk=%d side=%d st2=%02X mark=%d FD78=%02X' % (t, A, trk, side, st2, mark, fd78)
    if r:
        line += '  | seq: arm@%.2fms sec%d st2=%02X syncsec=%s addr=%s end=%s wraps=%d fbmiss=%d' % (
            r['arm_slot_ms'], r['arm_sec'], r['st2'], r.get('sync_sec'),
            ('%02X' % r['addr']) if r['addr'] is not None else None, r.get('end_ptr'),
            r['wraps'], r['fb_miss'])
    print(line)
if args.seqs:
    for r in s.seq:
        print('  %9.2f pc=%04X arm@%5.2fms sec%d st2=%02X wait=%s syncsec=%s pos=%s addr=%s end=%s '
              'wraps=%d fbmiss=%d' % (
                  r['arm_ms'], r['pc'], r['arm_slot_ms'], r['arm_sec'], r['st2'],
                  ('%.2f' % r['sync_wait_ms']) if 'sync_wait_ms' in r else None,
                  r.get('sync_sec'), r.get('sync_pos'),
                  ('%02X' % r['addr']) if r['addr'] is not None else None, r.get('end_ptr'),
                  r['wraps'], r['fb_miss']))
s.show()
