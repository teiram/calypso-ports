// test in.raw(352x288 or 352x240, 3 bytes) ntsc mono out.bin [trap] : the pins for 2 frames, one byte for each clock
#include "Vcomposite.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
int main(int c, char **v) {
    int ntsc = atoi(v[2]), mono = atoi(v[3]), W = 352, H = ntsc ? 240 : 288, LINES = ntsc ? 262 : 312;
    std::vector<unsigned char> p(W*H*3); FILE *f = fopen(v[1], "rb"); if (fread(p.data(), 1, p.size(), f) != p.size()) return 1; fclose(f);
    Vcomposite t; t.ntsc = ntsc; t.mono = mono; t.trap = c > 5 && atoi(v[5]); f = fopen(v[4], "wb"); std::vector<unsigned char> o;
    const int DIV = CLK/7000000, DOTS = ntsc ? 445 : 448;   // dots of 7 MHz
    for (int n = 0; n < 2*LINES; n++) for (int x = 0; x < DOTS; x++) {
        int l = n%LINES, y = l - (LINES - H - 3), px = x - 77; bool hs = x < 33, vs = l < 4; bool in = y >= 0 && y < H && px >= 0 && px < W;
        unsigned char *q = in ? &p[(y*W + px)*3] : 0; t.r = in ? q[0]>>4 : 0; t.g = in ? q[1]>>4 : 0; t.b = in ? q[2]>>4 : 0; t.hs = hs; t.cs_n = !(hs ^ vs);
        for (int k = 0; k < DIV; k++) { t.clk = 0; t.eval(); t.clk = 1; t.eval(); o.push_back(t.csync<<4 | t.lum); } }
    fwrite(o.data(), 1, o.size(), f); fclose(f);
}
