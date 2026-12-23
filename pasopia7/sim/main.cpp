// Vtb romfolder seconds prefix 'keys'
// Keys from the 3rd second, or the one of KEYS, as on a US keyboard: | = Enter, ~ = 1 s wait, ^ = Esc.
// LCD=1 and ORIG=1 choose the other models, TURBO=1 the speed of the tapes. IO=file lists the accesses to the ports.
// Writes prefix1.ppm... each second and prefix.ppm, the last frame for the monitor (800x524), and prefix.snd, the sound at 48 kHz, 16 bits.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>

static const long CLK = 57000000;

int main(int argc, char **argv) {
    std::string dir = argv[1], out = argv[3], keys = argc > 4 ? argv[4] : "";
    double seconds = atof(argv[2]);
    std::map<char, int> scan = {{'^',0x76},{'a',0x1c},{'b',0x32},{'c',0x21},{'d',0x23},{'e',0x24},{'f',0x2b},{'g',0x34},{'h',0x33},{'i',0x43},{'j',0x3b},
        {'k',0x42},{'l',0x4b},{'m',0x3a},{'n',0x31},{'o',0x44},{'p',0x4d},{'q',0x15},{'r',0x2d},{'s',0x1b},{'t',0x2c},{'u',0x3c},{'v',0x2a},
        {'w',0x1d},{'x',0x22},{'y',0x35},{'z',0x1a},{'0',0x45},{'1',0x16},{'2',0x1e},{'3',0x26},{'4',0x25},{'5',0x2e},{'6',0x36},{'7',0x3d},
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a}};
    std::map<char, char> shifted = {{'!','1'},{'@','2'},{'#','3'},{'$','4'},{'%','5'},{'&','7'},{'*','8'},{'(','9'},{')','0'},{'+','='},{':',';'},{'"','\''},{'<',','},{'>','.'},{'?','/'}};
    struct Byte { int index; unsigned addr; unsigned char data; };
    std::vector<Byte> rom;
    const char *names[] = {"/PASOPIA7.ROM", "/PASOPIA7.R01", "/PASOPIA7.R02"};
    for (int i = 0; i < 3; i++) if (FILE *f = fopen((dir + names[i]).c_str(), "rb")) {
        unsigned a = 0;
        for (int c; (c = fgetc(f)) != EOF;) rom.push_back({i, a++, (unsigned char)c});
        fclose(f);
    }
    Vtb *t = new Vtb;
    t->init = 1; t->reset = 1;
    t->lcd = getenv("LCD") != nullptr; t->orig = getenv("ORIG") != nullptr; t->turbo = getenv("TURBO") != nullptr;
    FILE *io = getenv("IO") ? fopen(getenv("IO"), "w") : nullptr, *snd = fopen((out + ".snd").c_str(), "wb");
    const int W = 800, H = 524;
    std::vector<unsigned short> fb(W * H), done(W * H);
    int x = 0, y = 0, width = 0, height = 0; bool ohs = true, ovs = true;
    auto picture = [&](std::string name) {
        FILE *f = fopen(name.c_str(), "wb");
        fprintf(f, "P6\n%d %d\n255\n", W, H);
        for (unsigned short c : done) { fputc((c >> 8 & 15) * 17, f); fputc((c >> 4 & 15) * 17, f); fputc((c & 15) * 17, f); }
        fclose(f);
    };
    long lost = 0, late = 0, frames = 0, frame_t = 0, frame_len = 0, fetches = 0;
    size_t p = 0, key = 0; int step = 0, pix = 0; long key_t = (getenv("KEYS") ? atof(getenv("KEYS")) : 3) * CLK, start = 0; int toggle = 0;
    for (long n = 0; n < (long)(seconds * CLK); n++) {
        if (n == 10) t->init = 0;
        if (n && n % CLK == 0) picture(out + std::to_string(n / CLK) + ".ppm");
        t->wr = 0;
        if (t->ready && !start) start = n;
        // a byte every 20 clocks
        t->download = start && p < rom.size();
        if (t->download && n % 20 == 0) { t->wr = 1; t->index = rom[p].index; t->addr = rom[p].addr; t->data = rom[p].data; p++; }
        if (start && p == rom.size()) t->reset = 0;
        if (n >= key_t && key < keys.size()) {
            char c = keys[key];
            if (c == '~') { key++; key_t = n + CLK; }
            else {
                bool sh = shifted.count(c), skip = (step == 0 || step == 3) && !sh;
                if (!skip) { toggle ^= 1; t->ps2_key = toggle << 10 | (step < 2) << 9 | (step == 0 || step == 3 ? 0x12 : scan[sh ? shifted[c] : c]); }
                key_t = n + (skip ? 1 : CLK / 22);
                if (++step == 4) { step = 0; key++; }
            }
        }
        bool pixel = (pix += 25) >= 57;
        if (pixel) pix -= 57;
        t->clk = 0; t->clk_pixel = pixel; t->eval();
        t->clk = 1; t->clk_pixel = 0; t->eval();
        if (t->lost) lost++;
        if (t->late && n > CLK * 3 / 4) { if (!late) printf("first late character at %.6f\n", n / (double)CLK); late++; }
        if (t->fetch) fetches++;
        if (io && (t->io_wr || t->io_rd)) fprintf(io, "%.6f %c %02x %02x\n", n / (double)CLK, t->io_wr ? 'w' : 'r', t->io_port & 255, t->io_data);
        if (n % 1187 == 0) { short s = t->audio; fwrite(&s, 2, 1, snd); }
        if (pixel) {
            if (!t->hs && ohs) { width = x; x = 0; y++; }
            if (!t->vs && ovs) { height = y; y = 0; done = fb; frames++; frame_len = n - frame_t; frame_t = n; }
            ohs = t->hs; ovs = t->vs;
            if (x < W && y < H) fb[y * W + x] = t->rgb;
            x++;
        }
    }
    printf("frames %ld, %d x %d, %.3f Hz, characters late %ld, ticks lost %ld, fetches %ld\n", frames, width, height,
           frame_len ? CLK / (double)frame_len : 0, late, lost, fetches);
    picture(out + ".ppm");
    fclose(snd);
    if (io) fclose(io);
}
