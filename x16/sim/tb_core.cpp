// The whole core with the test program. Writes a picture (PPM) of some frames.
#include "Vtb_core.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
int main(int c, char **v) {
    Verilated::commandArgs(c, v); Vtb_core t; long ms = atol(v[1]); int every = c > 2 ? atoi(v[2]) : 10; const char *dir = c > 3 ? v[3] : ".";
    std::vector<unsigned char> p(640 * 480 * 3); int x = 0, y = 0, f = 0, shown = 0; bool ovs = 1, ohs = 1, row = 0; int leds = -1; long n = ms * 100667L;
    for (long i = 0; i < n; i++) {
        // edges of 100 MHz, with 50 and 25 in phase
        t.init = i < 200; t.clk100 = 1; t.clk50 = !(i & 1); t.clk25 = !(i & 2); t.eval(); t.sdram_clk = 1; t.eval();
        if (!(i & 3)) {
            if (t.de) { if (x < 640 && y < 480) { p[(y * 640 + x) * 3] = t.r * 17; p[(y * 640 + x) * 3 + 1] = t.g * 17; p[(y * 640 + x) * 3 + 2] = t.b * 17; } x++; row = 1; }
            else if (row) { row = 0; x = 0; y++; }
            if (!t.vs && ovs) { if (f % every == 0 && y >= 480) { char s[200]; sprintf(s, "%s/f%04d.ppm", dir, f); FILE *o = fopen(s, "wb"); fprintf(o, "P6 640 480 255\n"); fwrite(p.data(), 1, p.size(), o); fclose(o); shown++; } f++; y = 0; x = 0; }
            ovs = t.vs;
            if (t.leds != leds) { leds = t.leds; if (f < 400 && (leds & 0x6f) != 0) printf("%.3f ms LEDs %02x\n", i / 100667.0, leds); fflush(stdout); }
        }
        t.clk100 = 0; t.eval(); t.sdram_clk = 0; t.eval();
    }
    printf("%d frames, SDRAM errors %d, overflow %d\n", f, t.chip_errors, t.overflow);
}
