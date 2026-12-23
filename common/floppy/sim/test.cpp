// Test of floppy.sv: test disk1 disk2 [operations] [seed] [normal]
// Reads and writes sectors as a program does, by polling, with an io controller of its own, and
// compares with the images. "normal" is the original speed.
#include "Vfloppy.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>
typedef std::vector<unsigned char> Bytes;
static const long CLK = 35468950;
static Vfloppy *t;
static long now = 0, blocks_rd = 0, blocks_wr = 0;
static Bytes img[2], want[2];
static int st = 0, sc = 0, bi = 0, un = 0;

static void tick() {
    t->sd_buff_wr = 0;
    switch (st) {
    case 0: if (t->sd_rd | t->sd_wr) { un = (t->sd_rd | t->sd_wr) == 2; st = t->sd_rd ? 1 : 3; sc = 20000 + rand() % 40000; } break;
    case 1: if (--sc == 0) { t->sd_ack = 1; bi = 0; sc = 28; t->sd_buff_addr = 0; st = 2; blocks_rd++; } break;
    case 2: if (--sc == 14) { size_t a = (size_t)t->sd_lba * 512 + bi; t->sd_buff_dout = a < img[un].size() ? img[un][a] : 0; t->sd_buff_wr = 1; }
            else if (sc == 0) { if (++bi == 512) { t->sd_ack = 0; st = 5; sc = 100; } else { t->sd_buff_addr = bi; sc = 28; } } break;
    case 3: if (--sc == 0) { t->sd_ack = 1; bi = 0; sc = 28; t->sd_buff_addr = 0; st = 4; blocks_wr++; } break;
    case 4: if (--sc == 0) { size_t a = (size_t)t->sd_lba * 512 + bi; if (a < img[un].size()) img[un][a] = t->sd_buff_din;
                if (++bi == 512) { t->sd_ack = 0; st = 5; sc = 100; } else { t->sd_buff_addr = bi; sc = 28; } } break;
    case 5: if (--sc == 0) st = 0; break;
    }
    t->clk = 0; t->eval(); t->clk = 1; t->eval(); now++;
}
static void out(int a, int v) { t->sel = 1; t->addr = a; t->din = a < 4 ? ~v : v; t->wr = 1; for (int i = 0; i < 15; i++) tick(); t->wr = 0; t->sel = 0; for (int i = 0; i < 95; i++) tick(); }
static int in(int a) { t->sel = 1; t->addr = a; t->rd = 1; for (int i = 0; i < 20; i++) tick(); int v = t->dout; t->rd = 0; t->sel = 0; for (int i = 0; i < 90; i++) tick(); return (a < 4 ? ~v : v) & 255; }

struct Sector { int c, h, r, n, st2; size_t at; };
static std::map<int, std::vector<Sector>> parse(const Bytes &d) {
    std::map<int, std::vector<Sector>> m;
    if (d[0x1f] == 0) { // D88
        for (int k = 0; k < 164; k++) {
            size_t p = d[0x20 + 4 * k] | d[0x21 + 4 * k] << 8 | d[0x22 + 4 * k] << 16; if (!p) continue;
            for (int n = d[p + 4]; n--;) { const unsigned char *e = &d[p]; m[k].push_back({e[0], e[1], e[2], e[3], e[7] ? 0x40 : 0, p + 16}); p += 16 + (e[14] | e[15] << 8); }
        }
        return m;
    }
    bool ext = d[0] == 'E'; int T = d[0x30], S = d[0x31]; size_t at = 256;
    for (int k = 0; k < T * S; k++) {
        size_t size = ext ? d[0x34 + k] * 256 : d[0x32] | d[0x33] << 8; if (!size) continue;
        size_t p = at + 256; auto &v = m[S == 2 ? k : k * 2];
        for (int i = 0; i < d[at + 0x15]; i++) { const unsigned char *e = &d[at + 0x18 + 8 * i]; v.push_back({e[0], e[1], e[2], e[3], e[5], p}); p += ext ? e[6] | e[7] << 8 : 128 << e[3]; }
        at += size;
    }
    return m;
}
static int errors = 0;
static void bad(const char *w, long a = 0, long b = 0) { if (errors++ < 12) printf("ERROR %s %ld %ld at %.4f s\n", w, a, b, now / (double)CLK); }
static int wait_done(double s = 3) { long e = now + (long)(s * CLK); int v; while ((v = in(0)) & 1) if (now > e) { bad("busy for ever", v); break; } return v; }
static int seek(int track) { out(3, track); out(0, 0x18); int v = wait_done(); if (v & 0x10) bad("seek", track, v); if (in(1) != track) bad("track register", track, in(1)); return v; }

int main(int argc, char **argv) {
    for (int i = 0; i < 2; i++) { FILE *f = fopen(argv[1 + i], "rb"); for (int c; (c = fgetc(f)) != EOF;) img[i].push_back(c); fclose(f); want[i] = img[i]; }
    int ops = argc > 3 ? atoi(argv[3]) : 200; srand(argc > 4 ? atoi(argv[4]) : 1); bool normal = argc > 5;
    std::map<int, std::vector<Sector>> dir[2] = {parse(img[0]), parse(img[1])};
    t = new Vfloppy; t->fast = !normal; t->reset = 1; for (int i = 0; i < 100; i++) tick(); t->reset = 0;
    for (int i = 0; i < 2; i++) { t->img_size = img[i].size(); t->img_mounted = 1 << i; for (int k = 0; k < 50; k++) tick(); t->img_mounted = 0; for (int k = 0; k < 200; k++) tick(); }
    out(4, 0x84); if (in(0) & 0x80) for (int i = 0; i < 3000 && in(0) & 0x80; i++);
    if (in(0) & 0x80) bad("not ready");
    out(0, 0x0b); int v = wait_done(5); if ((v & 0x85) != 4) bad("restore", v);
    int reads = 0, writes = 0, multi = 0, ids = 0, missing = 0;
    for (int k = 0; k < ops && errors < 12; k++) {
        int u = rand() & 1; auto it = dir[u].begin(); std::advance(it, rand() % dir[u].size()); int cyl = it->first >> 1, side = it->first & 1; auto &s = it->second;
        out(4, 0x84 | u); out(5, side);
        if (k < 4 || rand() % 8 == 0) { out(0, 0x08); v = wait_done(5); if ((v & 0x85) != 4) bad("restore", v); }
        out(1, in(1)); // each drive has its own position: find it with a restore the first time
        static int pos[2] = {-1, -1};
        if (pos[u] < 0) { out(0, 0x08); wait_done(5); pos[u] = 0; }
        if (in(1) == 0 && pos[u] != 0) { }
        out(0, 0x08); wait_done(5);
        v = seek(cyl); if (v & 0x80) bad("not ready after the seek", v);
        int what = rand() % 10; const Sector &x = s[rand() % s.size()]; int len = 128 << x.n;
        if (what < 5) {
            out(2, x.r); out(0, 0x80); for (int i = 0; i < 20; i++) tick();
            int n = 0; long e = now + 2 * CLK;
            while ((v = in(0)) & 1) { if (v & 2) { int b = in(3); if (n < len && b != want[u][x.at + n]) bad("byte", n, b); n++; } if (now > e) { bad("read without end"); break; } }
            if (n != len) bad("length", n, len); if (v & 0xdf) bad("status", v); if (((v >> 5) & 1) != ((x.st2 >> 6) & 1)) bad("deleted", v); reads++;
        } else if (what < 8) {
            out(2, x.r); out(0, 0xa0); int n = 0; long e = now + 2 * CLK;
            while ((v = in(0)) & 1) { if (v & 2) { int b = rand() & 255; if (n < len) want[u][x.at + n] = b; out(3, b); n++; } if (now > e) { bad("write without end"); break; } }
            if (n != len) bad("written", n, len); if (v) bad("status of the write", v); writes++;
        } else if (what == 8) {
            // the whole track with one command, cut with an interrupt, as the IPL
            std::map<int, const Sector *> by; int lo = 999; for (auto &q : s) { by[q.r] = &q; lo = std::min(lo, q.r); }
            out(2, lo); out(0, 0x94); int total = 0; long e = now + 6 * CLK;
            for (int r = lo; by.count(r) && now < e; r++) for (int i = 0; i < 128 << by[r]->n;) { v = in(0); if (!(v & 1)) { bad("end of the track", r, i); r = 999; break; } if (v & 2) { int b = in(3); if (b != want[u][by[r]->at + i]) bad("byte of the track", r, i); i++; total++; } if (now > e) break; }
            if (now >= e) bad("track without end", total);
            out(0, 0xd8); wait_done(); v = in(0); if (v & ~0x20) bad("status after the interrupt", v); multi++;
        } else {
            out(0, 0xc0); int b[6], n = 0; while ((v = in(0)) & 1) if (v & 2) { int q = in(3); if (n < 6) b[n] = q; n++; }
            bool ok = false; for (auto &q : s) ok |= n == 6 && b[0] == q.c && b[1] == q.h && b[2] == q.r && b[3] == q.n; if (!ok) bad("address", n, b[2]); ids++;
            out(2, 99); out(0, 0x80); v = wait_done(4); if (!(v & 0x10)) bad("a sector that does not exist", v); missing++;
        }
    }
    for (int i = 0; i < 2; i++) { size_t d = 0; for (size_t a = 0; a < img[i].size(); a++) d += img[i][a] != want[i][a]; if (d) bad("bytes different in the image", i, d); }
    printf("%s: %d sectors read, %d written, %d tracks, %d addresses, %d missing; %ld blocks read, %ld written; %.1f s; %d errors\n", argv[1], reads, writes, multi, ids, missing, blocks_rd, blocks_wr, now / (double)CLK, errors);
    return errors != 0;
}
