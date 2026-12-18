// Asks the MultiFont card for characters and compares the patterns with those of the ROM file,
// in the order of the manual. From the folder of a build of sim/build.sh, that has t48.v:
//   verilator --cc --exe --build -Wno-fatal --top-module multifont --Mdir mf <port>/rtl/multifont.sv t48.v <port>/sim/multifont_test.cpp
//   mf/Vmultifont qx10.rom
#include "Vmultifont.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <vector>

static Vmultifont *t;
static std::vector<unsigned char> rom;
static long clocks, irqs;
static int wait_rom = 0;

static void tick() {
    t->clk = 0; t->eval();
    if (wait_rom && --wait_rom == 0) t->font_dout = t->font_addr < rom.size() ? rom[t->font_addr] : 0;
    t->clk = 1; t->eval(); clocks++;
    if (t->font_rd) wait_rom = 30; // as the SDRAM with much traffic
}
static int rd(int a0) { t->a0 = a0; t->eval(); int v = t->dout; t->cs = t->rd = 1; tick(); t->cs = t->rd = 0; for (int i = 0; i < 20; i++) tick(); return v; }
static void wr(int a0, int v) { t->a0 = a0; t->din = v; t->cs = t->wr = 1; tick(); t->cs = t->wr = 0; for (int i = 0; i < 20; i++) tick(); }
static int until(int mask, int value) { for (long i = 0; i < 400000; i++) { int s = rd(1); if ((s & mask) == value) return s; } puts("the card does not answer"); exit(1); }

// the 18 x 16 dots: the 16 lines of the ROM and then two lines made of its first and last bits
static void pattern(int code, int line[18], int &flags) {
    const unsigned char *c = &rom[code * 32];
    int first[2] = {0, 0}, last[2] = {0, 0};
    for (int i = 0; i < 16; i++) {
        line[i] = (c[i * 2] & 0x7f) << 8 | (c[i * 2 + 1] & 0xfe);
        first[i / 8] = first[i / 8] << 1 | c[i * 2] >> 7;
        last[i / 8] = last[i / 8] << 1 | (c[i * 2 + 1] & 1);
    }
    line[16] = (first[0] & 0x7f) << 8 | (first[1] & 0xfe);
    line[17] = (last[0] & 0x7f) << 8 | (last[1] & 0xfe);
    flags = (first[0] >> 7) << 3 | (last[0] >> 7) << 2 | (first[1] & 1) << 1 | (last[1] & 1);
}
static int rev(int v) { int r = 0; for (int i = 0; i < 8; i++) r |= (v >> i & 1) << (7 - i); return r; }

int main(int argc, char **argv) {
    FILE *f = fopen(argv[1], "rb"); for (int c; (c = fgetc(f)) != EOF;) rom.push_back(c); fclose(f);
    int rounds = argc > 2 ? atoi(argv[2]) : 60; srand(argc > 3 ? atoi(argv[3]) : 1);
    t = new Vmultifont; t->reset = 1; for (int i = 0; i < 2000; i++) tick(); t->reset = 0; for (int i = 0; i < 60000; i++) tick();
    if (rd(1) & 0x83) { puts("not ready after the reset"); return 1; }
    wr(1, 0); if (!t->irq) { puts("no interrupt"); return 1; }
    rd(1); if (t->irq) { puts("the interrupt stays"); return 1; }
    // errors: a command without the bit 7, and a code out of the range
    wr(0, 0x00); until(0x02, 0x02); wr(0, 0xc0); until(0x01, 0); wr(0, 0); until(0x01, 0); wr(0, 0x0f); until(0x02, 0x02);
    int bad = 0; long time = 0, n = 0;
    for (int r = 0; r < rounds; r++) {
        int code = rand() % 0xc00, dma = rand() & 1; long start = clocks;
        for (int b : {0xc0 | dma, code & 255, code >> 8}) { until(0x01, 0); wr(0, b); }
        until(0x80, 0x80); if (!t->irq) irqs++;
        int line[18], flags, got[37]; pattern(code, line, flags);
        for (int i = 0; i < 37; i++) { until(0x80, 0x80); got[i] = rd(0); }
        time += clocks - start; n++;
        for (int i = 0; i < 37; i++) {
            int want = i == 0 ? 0x40 | flags : (i - 1) & 1 ? line[(i - 1) / 2] & 255 : line[(i - 1) / 2] >> 8;
            if (i && dma) want = want == 0x67 ? 0 : rev(want); // the table of the card has this error
            if (got[i] != want) { if (bad < 12) printf("code %03x dma %d byte %d: %02x, not %02x\n", code, dma, i, got[i], want); bad++; }
        }
    }
    printf("%d characters, %d bytes different, %.1f ms each\n", rounds, bad, time / 32e3 / n);
}
