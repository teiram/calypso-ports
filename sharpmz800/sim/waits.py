#!/usr/bin/env python3
"""Measures the wait states of the video RAM and compares them with the rules of mz800emu
(mz800_vramwait.h), that match a real MZ-800. Usage: waits.py <folder of build.sh>"""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

OUT = os.path.abspath(sys.argv[1])
LINE = 1136
BODY = [0x7E, 0x77, 0x77, 0x00, 0x7E, 0x7E, 0x77, 0x7E, 0x77, 0x00, 0x00, 0x77, 0x77, 0x77, 0x00, 0x7E]


def slot(t, m700):
    """start of the first slot for the CPU at t or later"""
    while True:
        p = t % LINE
        if p % 8 == 0:
            if p <= (312 if m700 else 320) or p >= 960: return t
            if not m700 and p >= 336 and p % 16 == 0: return t
        t += 1


def waits(t1, release):
    return max(0, (release - t1 - 5 + 4) // 5)


def run(dmd):
    m700, two = dmd & 8, not dmd & 12
    w = f'{OUT}/wait_{dmd}'
    os.makedirs(w + '/rom', exist_ok=True)
    rom = open(f'{OUT}/rom/mz800.hex').read().split()
    rom[0:3] = ['c3', '00', '20']
    open(w + '/rom/mz800.hex', 'w').write('\n'.join(rom))
    code = [0xF3, 0x3E, dmd, 0xD3, 0xCE] + ([] if m700 else [0xDB, 0xE0]) + [0x21, 0x00, 0xD1 if m700 else 0x81]
    loop = 0x2000 + len(code)
    code += BODY + [0x18, 256 - len(BODY) - 2]
    open(w + '/ram.hex', 'w').write('@2000\n' + '\n'.join('%02x' % b for b in code) + '\n')
    subprocess.run([f'{OUT}/obj/Vtb', '0.12', 'o', ''], cwd=w, capture_output=True, env={**os.environ, 'TRACE': 't.txt'})
    tr = [(int(a), int(b, 16), int(c)) for a, b, c in (l.split() for l in open(w + '/t.txt'))]
    tr = [x for x in tr if loop <= x[1] < loop + len(BODY) + 2][40:]
    # CLK0, with the start of a line at a multiple of LINE
    base = (tr[0][2] + 186) % LINE - tr[0][0] // 2
    free = n = bad = 0
    seen = set()
    for (a, pc, h), (b, _, _) in zip(tr, tr[1:]):
        op = (BODY + [0x18, 0])[pc - loop]
        if op not in (0x7E, 0x77): continue
        t1 = a // 2 + base + 20 + LINE * 1000
        assert (t1 - 20 - h - 186) % LINE == 0
        if op == 0x7E:
            tw = waits(t1, slot(max(t1 + 5, free + 1), m700) + 9)
        else:
            tw = waits(t1, free)
            s = slot(t1 + 5 * tw + 13, m700)
            free = (slot(s + 1, m700) if two else s) + 9
        got = (b - a) // 10 - 7
        n += 1
        bad += got != tw
        seen.add(tw)
        if got != tw and bad < 4: print(f'mode {dmd}: {"read" if op == 0x7E else "write"} at {t1 % LINE}: {got}, expected {tw}')
    return bad, f'mode {dmd}: {n} accesses, {bad} different, waits from {min(seen)} to {max(seen)}'


with ThreadPoolExecutor(3) as ex: res = list(ex.map(run, (0, 4, 8)))
print('\n'.join(r[1] for r in res))
sys.exit(any(r[0] for r in res))
