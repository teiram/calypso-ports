// The whole core with the test program. Writes a picture (PPM) of some frames.
#include "Vtb_core.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
int main(int c, char **v) {
    Verilated::commandArgs(c, v); Vtb_core t; long ms = atol(v[1]); int every = c > 2 ? atoi(v[2]) : 10; const char *dir = c > 3 ? v[3] : ".";
    std::vector<unsigned char> p(640 * 480 * 3); int x = 0, y = 0, f = 0, shown = 0; bool ovs = 1, ohs = 1, row = 0; int leds = -1; long n = ms * 100667L;
    // keys: each letter is a PS/2 code, pressed and released
    static const char *abc = "abcdefghijklmnopqrstuvwxyz0123456789 \n=,.\"*+()$"; static const unsigned char ps2[] = {0x1c,0x32,0x21,0x23,0x24,0x2b,0x34,0x33,0x43,0x3b,0x42,0x4b,0x3a,0x31,0x44,0x4d,0x15,0x2d,0x1b,0x2c,0x3c,0x2a,0x1d,0x22,0x35,0x1a,0x45,0x16,0x1e,0x26,0x25,0x2e,0x36,0x3d,0x3e,0x46,0x29,0x5a,0x55,0x41,0x49,0x52,0x3e,0x55,0x46,0x45,0x25};
    std::vector<int> ev; long tkey = c > 5 ? atol(v[4]) * 100667L : 1L << 60; if (c > 5) for (const char *q = v[5]; *q; q++) { const char *w = strchr(abc, *q == '|' ? 10 : *q); if (!w) continue; int k = w - abc; bool sh = k > 40 || k == 41; int code = ps2[k]; if (k == 41) code = 0x52; if (k == 42) code = 0x3e; if (sh) ev.push_back(0x212); ev.push_back(0x200 | code); ev.push_back(code); if (sh) ev.push_back(0x12); }
    size_t e = 0; bool tg = 0;
    for (long i = 0; i < n; i++) {
        // edges of 100 MHz, with 50 and 25 in phase
        t.init = i < 200; t.clk100 = 1; t.clk50 = !(i & 1); t.clk25 = !(i & 2); t.eval(); t.sdram_clk = 1; t.eval();
        if (i >= tkey && e < ev.size() && !(i & 3)) { tg = !tg; t.key = (tg << 10) | ev[e++]; tkey = i + 4000000; }
        if (!(i & 3)) {
            if (t.de) { if (x < 640 && y < 480) { p[(y * 640 + x) * 3] = t.r * 17; p[(y * 640 + x) * 3 + 1] = t.g * 17; p[(y * 640 + x) * 3 + 2] = t.b * 17; } x++; row = 1; }
            else if (row) { row = 0; x = 0; y++; }
            if (!t.vs && ovs) { if (f % every == 0 && y >= 480) { char s[200]; sprintf(s, "%s/f%04d.ppm", dir, f); FILE *o = fopen(s, "wb"); fprintf(o, "P6 640 480 255\n"); fwrite(p.data(), 1, p.size(), o); fclose(o); shown++; } f++; y = 0; x = 0; }
            ovs = t.vs;
            if (t.leds != leds) { leds = t.leds; if (f < 400 && (leds & 0x6f) != 0) printf("%.3f ms LEDs %02x\n", i / 100667.0, leds); fflush(stdout); }
        }
        t.clk100 = 0; t.eval(); t.sdram_clk = 0; t.eval();
    }
    printf("address of the CPU %04x\n", t.pc); printf("%d frames, SDRAM errors %d, overflow %d\n", f, t.chip_errors, t.overflow);
}
