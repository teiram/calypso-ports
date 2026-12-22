#!/usr/bin/env python3
"""Runs MZF programs in the simulation, started directly, and compares the video RAM and the
picture with a model of the GDG written apart. Usage: gfx.py <folder of build.sh> file.mzf ...
The model knows only the instructions of the tests of SharpMZ_MiSTer (verilator/tests/mz800)."""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

OUT = os.path.abspath(sys.argv[1])
JOBS = 8


class Gdg:
    def __init__(s):
        s.dmd = s.group = s.border = s.wmode = s.search = s.frame = s.sof = s.ssa = 0
        s.wp = s.rp = 1
        s.sw = s.sea = 125
        s.pal = [0] * 4
        s.v = [bytearray(8192) for _ in range(4)]

    def out(s, port, v):
        low, high = port & 255, port >> 8
        if low == 0xCC:
            s.wp, s.frame = v & 15, v >> 4 & 1
            s.wmode = ('REPLACE', 'REPLACE', 'PSET', 'PSET')[v >> 5 & 3] if v & 128 else ('SINGLE', 'EXOR', 'OR', 'RESET')[v >> 5 & 3]
        elif low == 0xCD: s.rp, s.frame, s.search = v & 15, v >> 4 & 1, v >> 7
        elif low == 0xCE: s.dmd = v & 15
        elif low == 0xCF:
            if high == 1: s.sof = s.sof & 0x300 | v
            if high == 2: s.sof = s.sof & 0xFF | (v & 3) << 8
            if high == 3: s.sw = v & 127
            if high == 4: s.ssa = v & 127
            if high == 5: s.sea = v & 127
            if high == 6: s.border = v & 15
        elif low == 0xF0:
            if v & 64: s.group = v & 3
            else: s.pal[v >> 4 & 3] = v & 15

    def scroll(s, a):
        sof, sw, ssa, sea = s.sof * 8, s.sw * 64, s.ssa * 64, s.sea * 64
        if not (sof and sw > sof and sea > ssa and s.ssa <= 120 and s.sea >= 5): return a
        if not ssa <= a < sea: return a
        return (a + sof - (sw if a >= sea - sof else 0)) & 8191

    def where(s, a):
        """physical address, planes as (number, bit of the registers)"""
        wide, rich = s.dmd >> 2 & 1, s.dmd >> 1 & 1
        p = [(a & 1, 0), (2 + (a & 1), 2)] if wide else [(i, i) for i in range(4)]
        a = a >> 1 if wide else a
        return (s.scroll(a) if rich or (s.dmd & 1) == s.frame else a), p, rich

    def write(s, a, d):
        a, planes, rich = s.where(a)
        for n, bit in planes:
            sel, old = s.wp >> bit & 1, s.v[n][a]
            if s.wmode in ('REPLACE', 'PSET'):
                if not rich and (bit >= 2) != bool(s.frame): continue
                new = (d if sel else 0) if s.wmode == 'REPLACE' else (old | d if sel else old & ~d)
            else:
                if not sel: continue
                new = {0: d, 'SINGLE': d, 'EXOR': old ^ d, 'OR': old | d, 'RESET': old & ~d}[s.wmode]
            s.v[n][a] = new & 255

    def read(s, a):
        a, planes, rich = s.where(a)
        r = 255
        for n, bit in planes:
            sel = s.rp >> bit & 1
            if s.search:
                if rich or (bit >= 2) == bool(s.frame): r &= s.v[n][a] if sel else ~s.v[n][a]
            elif sel: r &= s.v[n][a]
        return r & 255

    def picture(s):
        wide, rich, b = s.dmd >> 2 & 1, s.dmd >> 1 & 1, s.dmd & 1
        rows = []
        for y in range(200):
            row = []
            for x in range(40):
                p = [s.v[i][s.scroll(y * 40 + x)] for i in range(4)]
                for d in range(16):
                    if wide:
                        lo, hi = p[d >> 3] >> (d & 7) & 1, p[2 + (d >> 3)] >> (d & 7) & 1
                        c = s.pal[hi * 2 + lo] if rich else s.pal[hi if b else lo]
                    else:
                        c = sum((p[i] >> (d >> 1) & 1) << i for i in range(4))
                        if rich: c = s.pal[c & 3] if c >> 2 == s.group else c
                        else: c = s.pal[c >> 2 if b else c & 3]
                    row.append(c)
            rows.append(bytes(row))
        return rows


def model(code, org):
    g, ram, pc = Gdg(), bytearray(65536), org
    ram[org:org + len(code)] = code
    r = dict.fromkeys('ABCDEHL', 0)
    z = t = 0
    w16 = lambda hi, lo: r[hi] << 8 | r[lo]
    def set16(hi, lo, v): r[hi], r[lo] = v >> 8 & 255, v & 255
    rd = lambda a: g.read(a & 0x3FFF) if 0x80 <= a >> 8 < (0xC0 if g.dmd & 4 else 0xA0) else ram[a]
    def wr(a, v):
        if 0x80 <= a >> 8 < (0xC0 if g.dmd & 4 else 0xA0): g.write(a & 0x3FFF, v)
        else: ram[a] = v
    while True:
        op, n, nn = ram[pc], ram[pc + 1], ram[pc + 1] | ram[pc + 2] << 8
        pc += 1
        if op in (0xF3, 0x00): pass
        elif op == 0x3E: r['A'] = n; pc += 1
        elif op == 0x06: r['B'] = n; pc += 1
        elif op == 0x0E: r['C'] = n; pc += 1
        elif op == 0xD3: g.out(r['A'] << 8 | n, r['A']); pc += 1
        elif op == 0xDB: pc += 1
        elif op == 0xED and n == 0x79: g.out(w16('B', 'C'), r['A']); pc += 1
        elif op == 0x01: set16('B', 'C', nn); pc += 2
        elif op == 0x11: set16('D', 'E', nn); pc += 2
        elif op == 0x21: set16('H', 'L', nn); pc += 2
        elif op == 0x7C: r['A'] = r['H']
        elif op == 0x7D: r['A'] = r['L']
        elif op == 0x78: r['A'] = r['B']
        elif op == 0xAD: r['A'] ^= r['L']
        elif op == 0x2F: r['A'] ^= 255
        elif op == 0xAF: r['A'] = 0
        elif op == 0x36: wr(w16('H', 'L'), n); pc += 1
        elif op == 0xC3: pc = nn
        elif op == 0x73: wr(w16('H', 'L'), r['E'])
        elif op == 0x72: wr(w16('H', 'L'), r['D'])
        elif op == 0x0F: r['A'] = r['A'] >> 1 | (r['A'] & 1) << 7
        elif op == 0xB1: r['A'] |= r['C']; z = r['A'] == 0
        elif op == 0x77: wr(w16('H', 'L'), r['A'])
        elif op == 0x7E: r['A'] = rd(w16('H', 'L'))
        elif op == 0x12: wr(w16('D', 'E'), r['A'])
        elif op == 0x23: set16('H', 'L', w16('H', 'L') + 1)
        elif op == 0x13: set16('D', 'E', w16('D', 'E') + 1)
        elif op == 0x0B: set16('B', 'C', w16('B', 'C') - 1)
        elif op == 0x20: pc += 1 + (0 if z else n - 256 * (n > 127))
        elif op == 0x18:
            if n == 0xFE: return g
            pc += 1 + n - 256 * (n > 127)
        else: raise SystemExit('instruction %02x at %04x' % (op, pc - 1))


def run(f):
    name = os.path.basename(f)[:-4]
    d = open(f, 'rb').read()
    org, start, code = d[20] | d[21] << 8, d[22] | d[23] << 8, d[128:]
    w = f'{OUT}/gfx_{name}'
    os.makedirs(w + '/rom', exist_ok=True)
    rom = open(f'{OUT}/rom/mz800.hex').read().split()
    rom[0:3] = ['c3', '%02x' % (start & 255), '%02x' % (start >> 8)]
    open(w + '/rom/mz800.hex', 'w').write('\n'.join(rom))
    open(w + '/ram.hex', 'w').write('@%x\n' % org + '\n'.join('%02x' % b for b in code) + '\n')
    r = subprocess.run([f'{OUT}/obj/Vtb', os.environ.get('SECONDS', '1.6'), 'o', ''], cwd=w, capture_output=True, text=True,
                       env={**os.environ, 'VRAM': 'v.bin'})
    g = model(code, org)
    v, p = open(w + '/v.bin', 'rb').read(), open(w + '/o.idx', 'rb').read()
    bad = [sum(a != b for a, b in zip(v[i * 8192:], g.v[i][:8000])) for i in range(4)]
    want = g.picture()
    dots = sum(a != b for y in range(200) for a, b in zip(p[(46 + y) * 1136 + 154:], want[y]))
    edge = p[20 * 1136 + 20] != g.border or p[100 * 1136 + 153] != g.border or p[100 * 1136 + 794] != g.border
    ok = not any(bad) and not dots and not edge
    return ok, f'{"ok  " if ok else "FAIL"} {name:11} mode {g.dmd}: bytes different by plane {bad}, dots {dots}, border {"wrong" if edge else "ok"}'


with ThreadPoolExecutor(JOBS) as ex: res = list(ex.map(run, sys.argv[2:]))
print('\n'.join(r[1] for r in res))
sys.exit(not all(r[0] for r in res))
