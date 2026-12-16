// See build.sh
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb *t = new Vtb;
    int frames = atoi(argv[1]);
    std::string out = argv[2], keys = argc > 3 ? argv[3] : "";
    const long FRAME = 983040;
    std::map<char, int> scan;
    const char *l = "abcdefghijklmnopqrstuvwxyz0123456789 ,./;=";
    const unsigned char s[] = {0x1c, 0x32, 0x21, 0x23, 0x24, 0x2b, 0x34, 0x33, 0x43, 0x3b, 0x42, 0x4b, 0x3a, 0x31,
        0x44, 0x4d, 0x15, 0x2d, 0x1b, 0x2c, 0x3c, 0x2a, 0x1d, 0x22, 0x35, 0x1a, 0x45, 0x16, 0x1e, 0x26, 0x25, 0x2e,
        0x36, 0x3d, 0x3e, 0x46, 0x29, 0x41, 0x49, 0x4a, 0x4c, 0x55};
    for (int i = 0; l[i]; i++) scan[l[i]] = s[i];
    scan['|'] = 0x5a;
    scan['<'] = 0x66;
    // shifted: " + *
    std::map<char, char> shifted = {{'"', '2'}, {'+', ';'}, {'*', ':'}};
    scan[':'] = 0x54;

    // a packet of command 05 per event, as the io controller sends them
    std::vector<std::pair<long, std::vector<int>>> ev;
    long at = FRAME * 40;
    for (char c : keys) {
        if (c == '~') { at += FRAME * 50; continue; }
        bool sh = shifted.count(c);
        int k = scan[sh ? shifted[c] : c];
        if (sh) ev.push_back({at, {5, 0x12}});
        ev.push_back({at + FRAME, {5, k}});
        ev.push_back({at + FRAME * 3, {5, k}}); // repeated by the keyboard
        ev.push_back({at + FRAME * 4, {5, 0xf0, k}});
        if (sh) ev.push_back({at + FRAME * 5, {5, 0xf0, 0x12}});
        at += FRAME * 7;
    }

    size_t e = 0;
    int bit = -1, cnt = 0;
    t->spi_ss = 1;
    t->spi_sck = t->spi_di = 0;
    t->line_in = argc > 4 ? atoi(argv[4]) : 1;
    t->reset_n = 0;
    std::vector<unsigned char> tape;
    if (argc > 5) {
        FILE *f = fopen(argv[5], "rb");
        for (int c; (c = fgetc(f)) != EOF;) tape.push_back(c);
        fclose(f);
    }
    FILE *snd = fopen((out + ".snd").c_str(), "wb");
    long sum = 0;
    bool was_playing = false;

    const int W = 1536, H = 700;
    std::vector<unsigned char> fb(W * H), done(W * H);
    bool ohs = true, ovs = true;
    long hs_at = 0, vs_at = 0;
    int x = 0, y = 0, rows = 0;
    std::map<long, long> hp, hw, vp, vw;
    for (long n = 0; n < FRAME * frames; n++) {
        if (n == 1000) t->reset_n = 1;
        // the file arrives at frame 20, a byte every 32 clocks
        long dl = n - FRAME * 20;
        t->dl = dl >= 0 && dl < (long)(tape.size() + 2) * 32;
        t->dl_wr = t->dl && dl % 32 == 16 && dl / 32 < (long)tape.size();
        if (t->dl_wr) { t->dl_addr = dl / 32; t->dl_data = tape[dl / 32]; }
        // SPI at 6 MHz
        if (bit < 0 && e < ev.size() && n >= ev[e].first) { t->spi_ss = 0; bit = 0; cnt = -20; }
        if (bit >= 0) {
            auto &p = ev[e].second;
            if (cnt == 0) {
                if (bit == (int)p.size() * 8) { t->spi_ss = 1; bit = -1; e++; }
                else t->spi_di = (p[bit / 8] >> (7 - bit % 8)) & 1;
            }
            if (cnt == 4) t->spi_sck = 1;
            if (++cnt == 8) { t->spi_sck = 0; cnt = 0; bit++; }
        }
        t->clk = 1; t->eval();
        t->clk = 0; t->eval();
        sum += (t->line_out >> 1) + (t->line_out & 1) - 1;
        if (n % 1024 == 1023) { fputc(sum / 16, snd); sum = 0; }
        if (t->playing != was_playing) { printf("frame %.2f: tape %s\n", n / (double)FRAME, t->playing ? "on" : "off"); was_playing = t->playing; }
        if (x < W && y < H) fb[y * W + x] = t->r;
        x++;
        bool steady = n > FRAME * 5;
        if (!t->hs && ohs) { if (steady) hp[n - hs_at]++; hs_at = n; x = 0; y++; }
        if (t->hs && !ohs && steady) hw[n - hs_at]++;
        if (!t->vs && ovs) { if (steady) vp[n - vs_at]++; vs_at = n; rows = y; y = 0; done = fb; std::fill(fb.begin(), fb.end(), 0); }
        if (t->vs && !ovs && steady) vw[n - vs_at]++;
        ohs = t->hs; ovs = t->vs;
    }
    auto show = [](const char *n, std::map<long, long> &m) { printf("%s:", n); for (auto &p : m) printf(" %ld clocks x%ld", p.first, p.second); printf("\n"); };
    show("hsync period", hp); show("hsync width", hw); show("vsync period", vp); show("vsync width", vw);
    printf("lines %d\n", rows);
    FILE *f = fopen((out + ".ppm").c_str(), "wb");
    fprintf(f, "P6\n%d %d\n255\n", W / 2, rows);
    for (int j = 0; j < rows; j++) for (int i = 0; i < W; i += 2) { unsigned char c = done[j * W + i] * 17; fputc(c, f); fputc(c, f); fputc(c, f); }
    fclose(f);
    fclose(snd);
}
