// usage: Vtb_sys mos.bin char.bin seconds out.ppm
// Prints PC, R6 and a coarse screen (# = lit cell) every 0.5 s; writes the last frame as PPM.
#include "Vtb_sys.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cstring>

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sys *t = new Vtb_sys;
    std::vector<unsigned char> mos(6144), chr(2048);
    FILE *f = fopen(argv[1], "rb"); fread(mos.data(), 1, 6144, f); fclose(f);
    f = fopen(argv[2], "rb"); fread(chr.data(), 1, 2048, f); fclose(f);
    double secs = atof(argv[3]);
    const long long PS_SYS = 20833, PS_VID = 39683;
    long long t_sys = 0, t_vid = 0, now = 0, end = (long long)(secs * 1e12);
    long long dl = 0, nsys = 0;
    std::vector<unsigned char> img(640 * 288);
    int x = 0, y = 0, capturing = 0, frames = 0, oldvb = 0, oldbeep = 0;
    t->reset = 1;
    while (now < end) {
        if (t_sys <= t_vid) {
            now = t_sys;
            // drive inputs on the falling half: set before the rising edge
            if (dl < 6144 + 2048) {
                t->rom_wr = dl < 6144;
                t->crom_wr = dl >= 6144;
                t->dl_addr = dl < 6144 ? dl : dl - 6144;
                t->dl_data = dl < 6144 ? mos[dl] : chr[dl - 6144];
                dl++;
            } else {
                t->rom_wr = 0;
                t->crom_wr = 0;
                if (dl++ > 6144 + 2048 + 100) t->reset = 0;
            }
            t->clk_sys = 1; t->eval(); t->clk_sys = 0; t->eval();
            t_sys += PS_SYS;
            nsys++;
            oldbeep = t->beep;
            if (nsys % 24000000 == 0 && nsys) {
                printf("t=%.1fs pc=%04x r6=%d\n", nsys / 48e6, t->pc, t->r6);
                for (int r = 0; r < 24; r++) {
                    char line[81];
                    for (int c = 0; c < 80; c++) {
                        int lit = 0;
                        for (int yy = 0; yy < 12; yy++) for (int xx = 0; xx < 8; xx++) lit |= img[(r * 12 + yy) * 640 + c * 8 + xx];
                        line[c] = lit ? '#' : '.';
                    }
                    line[80] = 0;
                    if (strchr(line, '#')) printf("%2d %s\n", r, line);
                }
                fflush(stdout);
            }
        } else {
            now = t_vid;
            t->clk_vid = 1; t->eval();
            // after the edge: registered outputs belong to the new hc
            if (t->ce_out == 0) { // ce was 1 at this edge (toggles)
                if (oldvb && !t->vblank) { frames++; capturing = 1; y = 0; x = 0; }
                if (capturing && !t->hblank && !t->vblank && y < 288) {
                    img[y * 640 + x] = t->pix;
                    if (++x == 640) { x = 0; y++; }
                }
                oldvb = t->vblank;
            }
            t->clk_vid = 0; t->eval();
            t_vid += PS_VID;
        }
    }
    f = fopen(argv[4], "wb");
    fprintf(f, "P5 640 576 255\n");
    for (int yy = 0; yy < 576; yy++)
        for (int xx = 0; xx < 640; xx++) fputc(img[(yy / 2) * 640 + xx] ? 255 : 0, f);
    fclose(f);
    printf("frames %d\n", frames);
    delete t;
    return 0;
}
