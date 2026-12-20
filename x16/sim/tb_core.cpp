// The whole core with the test program. Writes a picture (PPM) of some frames.
#include "Vtb_core.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
int main(int c, char **v) {
    Verilated::commandArgs(c, v); Vtb_core t; long ms = atol(v[1]); int every = c > 2 ? atoi(v[2]) : 10; const char *dir = c > 3 ? v[3] : ".";
    std::vector<unsigned char> p(640 * 480 * 3); int x = 0, y = 0, f = 0, shown = 0; bool ovs = 1, ohs = 1, row = 0; int leds = -1; long n = ms * 100000L;
    // keys: each letter is a PS/2 code, pressed and released
    static const char *abc = "abcdefghijklmnopqrstuvwxyz0123456789 \n=,.\"*+()$:"; static const unsigned char ps2[] = {0x1c,0x32,0x21,0x23,0x24,0x2b,0x34,0x33,0x43,0x3b,0x42,0x4b,0x3a,0x31,0x44,0x4d,0x15,0x2d,0x1b,0x2c,0x3c,0x2a,0x1d,0x22,0x35,0x1a,0x45,0x16,0x1e,0x26,0x25,0x2e,0x36,0x3d,0x3e,0x46,0x29,0x5a,0x55,0x41,0x49,0x52,0x3e,0x55,0x46,0x45,0x25,0x4c};
    std::vector<int> ev; long tkey = c > 5 ? atol(v[4]) * 100000L : 1L << 60; if (c > 5) for (const char *q = v[5]; *q; q++) { if (*q == '~') { ev.push_back(0x207); continue; } /* F12 that stays pressed */ const char *w = strchr(abc, *q == '|' ? 10 : *q); if (!w) continue; int k = w - abc; bool sh = k > 40 || k == 41; int code = ps2[k]; if (k == 41) code = 0x52; if (k == 42) code = 0x3e; if (sh) ev.push_back(0x212); ev.push_back(0x200 | code); ev.push_back(code); if (sh) ev.push_back(0x12); }
    FILE *wav = getenv("WAV") ? fopen(getenv("WAV"), "wb") : 0;
    size_t e = 0; bool tg = 0; int sectors = 0, writes = 0; FILE *card = getenv("CARD") ? fopen(getenv("CARD"), "r+b") : 0; long csize = 0; if (card) { fseek(card, 0, SEEK_END); csize = ftell(card); }
    for (long i = 0; i < n; i++) {
        // edges of 100 MHz, with 50 and 25 in phase
        t.init = i < 200; t.clk100 = 1; t.clk50 = !(i & 1); t.clk25 = !(i & 2); t.eval(); t.sdram_clk = 1; t.eval();
        if (i >= tkey && e < ev.size() && !(i & 3)) { tg = !tg; t.key = (tg << 10) | ev[e++]; tkey = i + 1800000; }
        // Sound to WAV, joystick in JOY from the start, mouse that moves 1 to the right and down each 20 ms in MOUSE
        if (wav && i % 2048 == 0) { short a[2] = {(short)t.al, (short)t.ar}; fwrite(a, 2, 2, wav); }
        if (i == 0) { t.joy = getenv("JOY") ? strtol(getenv("JOY"), 0, 16) : 0; }
        if (getenv("MOUSE") && i > 100000000L && i % 2000000 == 0) { static int mt = 0; mt ^= 1; t.mouse = mt << 24 | 0xff << 16 | 1 << 8 | 0x28; }
        // The io controller: a sector each 300 us, 512 bytes of 400 ns
        if (!(i & 1) && card) {
            static long wait = 0; static int pos = -1; static bool wr; static unsigned char b[512]; t.bwr = 0;
            // mounted at MOUNT ms, and CARD2 at MOUNT2
            static long m1 = (getenv("MOUNT") ? atol(getenv("MOUNT")) : 2) * 100000L, m2 = getenv("MOUNT2") ? atol(getenv("MOUNT2")) * 100000L : 1L << 60;
            if (i / 2 == m2 / 2) { fclose(card); card = fopen(getenv("CARD2"), "r+b"); }
            t.mounted = (i > m1 && i < m1 + 100) || (i > m2 && i < m2 + 100); t.size = csize;
            if (pos < 0) { if (t.sd_rd || t.sd_wr) { if (!wait) wait = i + 30000; else if (i >= wait) { wr = t.sd_wr; pos = 0; wait = 0; t.ack = 1; t.baddr = 0; sectors++; if (!wr) { fseek(card, t.lba * 512L, SEEK_SET); if (fread(b, 1, 512, card) != 512) memset(b, 0, 512); } } } }
            else { int s = pos % 40, k = pos / 40; if (k < 512) { if (!wr && s == 20) { t.bdout = b[k]; t.bwr = 1; } if (wr && s == 20) b[k] = t.bdin; if (s == 38 && k < 511) t.baddr = k + 1; pos++; } else { t.ack = 0; pos = -1; if (wr) { writes++; fseek(card, t.lba * 512L, SEEK_SET); fwrite(b, 1, 512, card); fflush(card); } } }
        }
        if (!(i & 3)) {
            if (t.de) { if (x < 640 && y < 480) { p[(y * 640 + x) * 3] = t.r * 17; p[(y * 640 + x) * 3 + 1] = t.g * 17; p[(y * 640 + x) * 3 + 2] = t.b * 17; } x++; row = 1; }
            else if (row) { row = 0; x = 0; y++; }
            if (!t.vs && ovs) { if (f % every == 0 && y >= 480) { char s[200]; sprintf(s, "%s/f%04d.ppm", dir, f); FILE *o = fopen(s, "wb"); fprintf(o, "P6 640 480 255\n"); fwrite(p.data(), 1, p.size(), o); fclose(o); shown++; } f++; y = 0; x = 0; }
            ovs = t.vs;
            if (t.leds != leds) { leds = t.leds; if (f < 400 && (leds & 0x6f) != 0) printf("%.3f ms LEDs %02x\n", i / 100000.0, leds); fflush(stdout); }
        }
        t.clk100 = 0; t.eval(); t.sdram_clk = 0; t.eval();
    }
    printf("sectors %d, %d written\n", sectors, writes); printf("address of the CPU %04x\n", t.pc); printf("%d frames, SDRAM errors %d, overflow %d\n", f, t.chip_errors, t.overflow);
}
