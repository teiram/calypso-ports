// Draws random figures with gdc.sv and with a model of the algorithms of the uPD7220, and
// compares the video RAM, the cursor and what is read back.
//   verilator --cc --exe --build --public-flat-rw --top-module gdc --Mdir /tmp/gdc rtl/gdc.sv sim/gdc_test.cpp && /tmp/gdc/Vgdc
#include "Vgdc.h"
#include "Vgdc___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
typedef unsigned short u16;

static Vgdc *t;
static u16 mem[65536], ref[65536];
static int wait_mem, op_mem;
static long clocks;

static void tick() {
    t->ce = clocks % 8 == 0;
    t->clk = 0; t->eval();
    t->mem_done = 0;
    if (wait_mem && --wait_mem == 0) {
        if (op_mem == 1) t->mem_dout = mem[t->mem_addr & 0xffff];
        t->mem_done = 1;
    }
    t->clk = 1; t->eval(); clocks++;
    if (t->mem_rd) { op_mem = 1; wait_mem = 6 + rand() % 12; }
    if (t->mem_wr) { op_mem = 2; wait_mem = 6 + rand() % 12; mem[t->mem_addr & 0xffff] = t->mem_din; }
}

static int status() { t->a0 = 0; t->eval(); return t->dout; }

static void send(int a0, int v) {
    while (status() & 2) tick();
    t->a0 = a0; t->din = v; t->cs = t->wr = 1; tick(); t->cs = t->wr = 0; tick();
}
static void cmd(int c, std::vector<int> p = {}) { send(1, c); for (int v : p) send(0, v); }
static int get() {
    for (int i = 0; !(status() & 1); i++) { tick(); if (i > 100000) { puts("no data"); exit(1); } }
    t->a0 = 1; t->eval(); int v = t->dout; t->cs = t->rd = 1; tick(); t->cs = t->rd = 0; tick(); return v;
}
// the status does not tell when the transfers end
static void idle() { for (int i = 0; i < 4; i++) { tick(); while ((status() & 0xc) != 4 || t->rootp->gdc__DOT__state) tick(); } }

// the model
static int ead, mask, pitch, gd, mixed, graph, mod;
static void put(u16 pat, u16 m) {
    u16 &w = ref[ead & 0xffff];
    switch (mod) { case 0: w = (w & ~m) | (pat & m); break; case 1: w ^= pat & m; break; case 2: w &= ~(pat & m); break; case 3: w |= pat & m; }
}
static void next(int d) {
    int p = mixed && gd ? pitch >> 1 : pitch; d &= 7;
    if (d == 7 || d <= 1) ead += p;
    if (d >= 3 && d <= 5) ead -= p;
    if (d >= 1 && d <= 3) { if (mask & 0x8000) ead++; mask = ((mask << 1) | (mask >> 15)) & 0xffff; }
    if (d >= 5) { if (mask & 1) ead--; mask = ((mask >> 1) | (mask << 15)) & 0xffff; }
    ead &= 0x3ffff;
}
static bool bits() { return graph || (mixed && gd); }
static u16 pattern(u16 p, int i) { return bits() ? ((p >> (i & 15)) & 1 ? 0xffff : 0) : p; }
static int sx(int v) { return v & 0x2000 ? v - 0x4000 : v; }

int main(int argc, char **argv) {
    int rounds = argc > 1 ? atoi(argv[1]) : 3000;
    srand(argc > 2 ? atoi(argv[2]) : 1);
    t = new Vgdc; t->reset = 1; for (int i = 0; i < 5; i++) tick(); t->reset = 0;
    for (int i = 0; i < 65536; i++) mem[i] = ref[i] = rand();
    int count[8] = {0};
    for (int r = 0; r < rounds; r++) {
        int m = rand() % 3; mixed = m == 0; graph = m == 1;
        // the flashless mode, to draw at any moment, half of the times
        cmd(0x0f, {(m == 0 ? 0 : m == 1 ? 2 : 0x20) | (rand() & 1) << 4, 78, 2, 0x1a, 0x12, 1, 0x90, 0x11});
        pitch = 30 + rand() % 100; cmd(0x47, {pitch});
        int zoom = rand() % 3 ? 0 : rand() % 4; cmd(0x46, {zoom});
        int ra[16]; std::vector<int> v; for (int &x : ra) v.push_back(x = rand() & 255);
        cmd(0x70, v);
        mod = rand() & 3; cmd(0x20 | mod);
        ead = rand() & 0x3ffff; int dot = rand() & 15; mask = 1 << dot;
        cmd(0x49, {ead & 255, ead >> 8 & 255, ead >> 16 | dot << 4});
        if (rand() % 4 == 0) { mask = rand() % 2 ? 0xffff : rand() & 0xffff; cmd(0x4a, {mask & 255, mask >> 8}); }
        int dir = rand() & 7, kind = rand() % 8; gd = mixed ? rand() & 1 : 0; count[kind]++;
        auto figs = [&](int type, std::vector<int> w) {
            std::vector<int> p = {type << 3 | dir};
            for (size_t i = 0; i < w.size(); i++) { p.push_back(w[i] & 255); p.push_back((w[i] >> 8 & 0x3f) | (i == 0 ? gd << 6 : 0)); }
            cmd(0x4c, p);
        };
        u16 pat = ra[8] | ra[9] << 8;
        if (kind == 0) { // dots
            int dc = rand() % 20; figs(0, {dc}); cmd(0x6c);
            for (int i = 0; i <= dc; i++) { put(pattern(pat, i), mask); next(dir); }
        } else if (kind == 1) { // line
            int di = rand() % 200, dd = di ? rand() % (di + 1) : 0, d = 2 * dd - di, d2 = 2 * (dd - di), d1 = 2 * dd;
            figs(1, {di, d, d2, d1}); cmd(0x6c); d = sx(d & 0x3fff);
            for (int i = 0; i <= di; i++) {
                put(pattern(pat, i), mask);
                int q = dir & 1 ? (d < 0 ? dir + 1 : dir) : (d < 0 ? dir : dir + 1);
                d += d < 0 ? d1 : d2; next(q);
            }
        } else if (kind == 2) { // arc
            int rad = 1 + rand() % 120, dc = rand() % (rad * 7 / 10 + 1), dm = rand() % 3 ? 0 : rand() % (dc + 1);
            figs(4, {dc, rad - 1, 2 * (rad - 1), -1, dm}); cmd(0x6c);
            int D = rad - 1, err = -D, d = D + 1;
            for (int i = 0; i <= dc; i++) {
                if (i >= dm) put(pattern(pat, i), mask);
                int q = err < 0 ? (dir & 1 ? dir + 1 : dir) : (dir & 1 ? dir : dir + 1);
                if (err < 0) err += (i + 1) << 1; else { --d; err += (i - d + 1) << 1; }
                next(q);
            }
        } else if (kind == 3) { // rectangle
            int a = 1 + rand() % 60, b = 1 + rand() % 60, d = dir;
            figs(8, {3, a, b, -1, a}); cmd(0x6c);
            for (int i = 0; i < 4; i++) for (int j = 0; j < (i & 1 ? b : a); j++) {
                put(pattern(pat, j), mask); if (i && !j) d += 2; next(d);
            }
        } else if (kind == 4) { // character, or area
            int slant = rand() & 1, dc = rand() % 20, w = 1 + rand() % 20, d = dir, line = 0;
            figs(2 | slant << 4, {dc, w, w}); cmd(0x68);
            for (int i = 0; i <= dc; i++) {
                u16 p = ra[15 - (i & 7)] * 0x101;
                for (int z = 0; z <= zoom; z++, line++) {
                    for (int j = 0; j < w; j++) {
                        u16 q = pattern(p, line & 1 ? 15 - (j & 15) : j & 15);
                        for (int k = 0; k <= zoom; k++) { put(q, mask); if (j != w - 1 || k != zoom) next(d); }
                    }
                    static const int turn[2][4] = {{2, 2, -2, -2}, {1, 3, -3, -1}};
                    d += turn[slant][(line & 1) * 2]; next(d); d += turn[slant][(line & 1) * 2 + 1];
                }
            }
        } else if (kind == 5) { // words or bytes of the host
            int type = (int[]){0, 2, 3}[rand() % 3], n = 1 + rand() % 12, dc = rand() % 4 ? 0 : rand() % 30;
            figs(0, {dc}); cmd(0x20 | type << 3 | mod);
            int save = mask;
            for (int i = 0; i < n; i++) {
                int a = rand() & 255, b = rand() & 255; send(0, a); if (!type) send(0, b);
                int d = type == 0 ? a | b << 8 : a * 0x101; if (bits()) d = d & 1 ? 0xffff : 0;
                for (int k = 0; k <= (i ? 0 : dc); k++) { put(d, type == 0 ? mask : type == 2 ? mask & 255 : mask & 0xff00); mask = 0xffff; next(dir); mask = save; }
            }
        } else if (kind == 6) { // read
            int type = (int[]){0, 2, 3}[rand() % 3], n = 1 + rand() % 30; figs(0, {n}); cmd(0xa0 | type << 3);
            int save = mask; mask = 0xffff;
            for (int i = 0; i < n; i++) {
                int w = ref[ead & 0xffff], v = type == 0 ? w : type == 2 ? w & 255 : w >> 8;
                int g = get(); if (!type) g |= get() << 8;
                if (g != v) { printf("round %d read %d of %d: %04x, not %04x\n", r, i, n, g, v); return 1; }
                next(dir);
            }
            mask = save;
        } else { // DMA, to the memory
            int type = (int[]){0, 2, 3}[rand() % 3], bytes = (1 + rand() % 16) * 2; gd = 0;
            figs(0, {0, bytes - 1}); cmd(0x24 | type << 3 | mod);
            int save = mask, low = 0;
            for (int i = 0; i < bytes; i++) {
                for (int k = 0; !t->drq; k++) { tick(); if (k > 100000) { printf("round %d: no DREQ\n", r); return 1; } }
                int a = rand() & 255; t->dma_din = a; t->dack = 1; tick(); t->dack = 0; tick();
                if (type == 0 && !(i & 1)) { low = a; continue; }
                put(type == 0 ? low | a << 8 : a * 0x101, type == 0 ? mask : type == 2 ? mask & 255 : mask & 0xff00);
                mask = 0xffff; next(dir); mask = save;
            }
        }
        idle();
        for (int i = 0; i < 65536; i++) if (mem[i] != ref[i]) { printf("round %d kind %d mode %d dir %d: %04x has %04x, not %04x\n", r, kind, m, dir, i, mem[i], ref[i]); return 1; }
        cmd(0xe0); int c = get(); c |= get() << 8; c |= get() << 16; int k = get(); k |= get() << 8;
        if (c != ead || k != mask) { printf("round %d kind %d mode %d dir %d: cursor %05x %04x, not %05x %04x\n", r, kind, m, dir, c, k, ead, mask); return 1; }
    }
    printf("%d rounds right:", rounds); for (int c : count) printf(" %d", c); puts("");
}
