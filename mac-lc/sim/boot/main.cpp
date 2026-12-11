#include "Vtb.h"
#include "verilated.h"
#include <cstdlib>
// Half periods in integer femtoseconds: sums of doubles drift apart after some seconds.
// clk_sys is clk_mem / 2, with aligned edges.
int main(int c, char **v) {
    Verilated::commandArgs(c, v);
    Vtb t;
    const unsigned long end = strtoul(v[1], 0, 10) * 1000000000000UL;
    const unsigned long h[3] = {7692308, 19841268, 4960317}; // clk_mem, clk_vid, clk_psram
    unsigned long n[3] = {h[0], h[1], h[2]}, now = 0, k = 0, mem_edges = 0;
    t.locked = 0; t.nmi = 0; t.ms = 0;
    t.clk_mem = t.clk_sys = t.clk_vid = t.clk_psram = 0;
    t.eval();
    while (now < end) {
        now = n[0];
        for (int i = 1; i < 3; i++) if (n[i] < now) now = n[i];
        if (n[0] == now) {
            t.clk_mem = !t.clk_mem;
            if ((mem_edges++ & 1) == 0) t.clk_sys = !t.clk_sys;
            n[0] += h[0];
        }
        if (n[1] == now) { t.clk_vid = !t.clk_vid; n[1] += h[1]; }
        if (n[2] == now) { t.clk_psram = !t.clk_psram; n[2] += h[2]; }
        if (now > 2000000000UL) t.locked = 1;
        t.ms = now / 1000000000000UL;
        t.eval();
        if (Verilated::gotFinish()) break;
        if (!(++k & 0xfffff)) fflush(stdout);
    }
    t.final();
}
