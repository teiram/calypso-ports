// Draws a box with text-like blocks in the OSD and writes the picture to a
// file. The screen is located from the sync pulses, as a monitor does.
//   osd_tb picture mode border
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "Vosd_tb.h"

// In clocks of two dots and lines
static const struct { int hor, ver, width, height, hback, vback; } MODES[] = {
    {952, 934, 720, 900, 116, 25}, {844, 1066, 640, 1024, 124, 38}, {800, 900, 576, 864, 128, 32}, {900, 1000, 800, 900, 48, 96}};

int main(int argc, char **argv) {
    const int mode = atoi(argv[2]), border = atoi(argv[3]);
    const auto &m = MODES[mode];
    Vosd_tb t;
    t.mode = mode;
    t.border = border;
    const bool neg = mode == 0;
    auto clk = [&] { t.clk = 0; t.eval(); t.clk = 1; t.eval(); };
    auto byte = [&](int b) {
        for (int i = 7; i >= 0; i--) {
            t.SPI_DI = b >> i & 1; t.SPI_SCK = 0; clk(); clk(); t.SPI_SCK = 1; clk(); clk();
        }
        t.SPI_SCK = 0; clk();
    };
    t.SPI_SS3 = 1; clk();
    for (int l = 0; l < 16; l++) {
        t.SPI_SS3 = 0; clk(); byte(0x20 | l);
        for (int x = 0; x < 256; x++) byte(l == 0 || l == 15 || x < 8 || x > 247 ? 0xFF : x % 8 == 7 ? 0 : 0x3C);
        t.SPI_SS3 = 1; clk();
    }
    t.SPI_SS3 = 0; clk(); byte(0x41); t.SPI_SS3 = 1; clk();

    for (int i = 0; i < 1066 * 900 * 4; i++) clk();
    while (t.vs) clk();
    while (!t.vs) clk();
    while (t.vs) clk();
    // Now at the end of the vertical sync. The lines start with it
    std::vector<unsigned char> p(m.width * 2 * m.height * 3);
    int outside = 0, x0 = 9999, x1 = -1, y0 = 9999, y1 = -1, x = -1, y = 0;
    // End of the horizontal sync
    for (bool old = false, now = false; !old || now;) { old = now; clk(); now = t.hs ^ neg; }
    for (int n = 0; n < m.hor * m.ver - m.hor; n++) {
        int sx = n % m.hor - m.hback, sy = n / m.hor + 1 - m.vback;
        for (int k = 0; k < 2; k++) {
            int c = k ? t.right : t.left;
            bool in = sx >= 0 && sx < m.width && sy >= 0 && sy < m.height;
            if (c | t.blue) {
                outside += !in;
                int d = 2 * sx + k;
                x0 = d < x0 ? d : x0; x1 = d > x1 ? d : x1;
                y0 = sy < y0 ? sy : y0; y1 = sy > y1 ? sy : y1;
            }
            if (in) {
                unsigned char *q = &p[3 * (sy * m.width * 2 + 2 * sx + k)];
                q[0] = q[1] = c * 17;
                q[2] = (c | t.blue) * 17;
            }
        }
        clk();
    }
    printf("mode %d border %d: %.1f Hz, screen %d x %d, lit from (%d,%d) to (%d,%d), dots outside the screen %d\n", mode, border,
           53.25e6 / m.hor / m.ver, 2 * m.width, m.height, x0, y0, x1, y1, outside);
    FILE *f = fopen(argv[1], "wb");
    fprintf(f, "P6 %d %d 255\n", 2 * m.width, m.height);
    fwrite(p.data(), 1, p.size(), f);
    fclose(f);
}
