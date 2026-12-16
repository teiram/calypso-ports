// Vtb seconds prefix 'keys'
// Keys from the 1st second, as on a US keyboard: | = Enter, ~ = 1 s wait, ^ = Shift and Esc (BREAK).
// TAPE=file loads a MZF, LINE=file the levels of another run (its .lvl), PCG=1 adds the PCG-700,
// JOY=bits moves the first joystick (button 2, button 1, up, down, left, right),
// TRACE=file lists the fetches. Writes prefix.ppm, the last frame, prefix.snd, the sound at
// 48 kHz, and prefix.lvl, the level of the tape output every 64 clocks.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

static const long CLK = 35454545;

static std::vector<unsigned char> load(const char *env) {
    std::vector<unsigned char> d;
    if (const char *n = getenv(env)) {
        FILE *f = fopen(n, "rb");
        for (int c; (c = fgetc(f)) != EOF;) d.push_back(c);
        fclose(f);
    }
    return d;
}

int main(int argc, char **argv) {
    double seconds = atof(argv[1]);
    std::string out = argv[2], keys = argv[3];
    std::vector<unsigned char> tape = load("TAPE"), line = load("LINE");
    std::map<char, int> scan = {{'\x01',0x76},{'a',0x1c},{'b',0x32},{'c',0x21},{'d',0x23},{'e',0x24},{'f',0x2b},{'g',0x34},{'h',0x33},{'i',0x43},{'j',0x3b},
        {'k',0x42},{'l',0x4b},{'m',0x3a},{'n',0x31},{'o',0x44},{'p',0x4d},{'q',0x15},{'r',0x2d},{'s',0x1b},{'t',0x2c},{'u',0x3c},{'v',0x2a},
        {'w',0x1d},{'x',0x22},{'y',0x35},{'z',0x1a},{'0',0x45},{'1',0x16},{'2',0x1e},{'3',0x26},{'4',0x25},{'5',0x2e},{'6',0x36},{'7',0x3d},
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a},{'[',0x54},{']',0x5b},{'\\',0x5d},{'`',0x0e}};
    std::map<char, char> shifted = {{'^','\x01'},{'!','1'},{'@','2'},{'#','3'},{'$','4'},{'%','5'},{'&','7'},{'*','8'},{'(','9'},{')','0'},{'_','-'},{'+','='},{':',';'},{'"','\''},{'<',','},{'>','.'},{'?','/'},{'{','['},{'}',']'}};
    Vtb *t = new Vtb;
    t->reset = 1;
    t->line_on = !line.empty();
    t->pcg_on = getenv("PCG") != nullptr;
    t->joy_a = getenv("JOY") ? strtol(getenv("JOY"), nullptr, 2) : 0;
    FILE *snd = fopen((out + ".snd").c_str(), "wb"), *lvl = fopen((out + ".lvl").c_str(), "wb");
    FILE *trace = getenv("TRACE") ? fopen(getenv("TRACE"), "w") : nullptr;
    const int W = 568, H = 312;
    std::vector<unsigned char> fb(W * H * 3), done(W * H * 3);
    int x = 0, y = 0, px = 0; bool ohs = true, ovs = true, play = false, ob = false;
    size_t key = 0, p2 = 0; long key_t = CLK; int step = 0;
    long fields = 0, lines = 0, late = 0, beeps = 0;
    for (long n = 0; n < (long)(seconds * CLK); n++) {
        t->dl_wr = 0;
        // a byte every 20 clocks
        t->load_tape = n > 100 && (p2 < tape.size() || (!tape.empty() && n < 200));
        if (n > 200 && n % 20 == 0) {
            if (p2 < tape.size() && t->load_tape) { t->dl_wr = 1; t->dl_data = tape[p2++]; }
        }
        if (n > 5000) t->reset = 0;
        t->key_strobe = 0;
        if (n >= key_t && key < keys.size()) {
            char c = keys[key];
            if (c == '~') { key++; key_t = n + CLK; }
            else {
                bool sh = shifted.count(c);
                // shift, key, key up, shift up
                bool skip = (step == 0 || step == 3) && !sh;
                if (!skip) { t->key_strobe = 1; t->key_pressed = step < 2; t->key_code = step == 0 || step == 3 ? 0x12 : scan[sh ? shifted[c] : c]; }
                key_t = n + (skip ? 1 : CLK / 16);
                if (++step == 4) { step = 0; key++; }
            }
        }
        if (!line.empty()) t->line_in = (size_t)(n / 64) < line.size() ? line[n / 64] : 0;
        t->clk = 0; t->eval();
        if (++px == 4) {
            px = 0;
            if (x < W && y < H) { unsigned char *p = &fb[(y * W + x) * 3]; p[0] = t->r ? 255 : 0; p[1] = t->g ? 255 : 0; p[2] = t->b ? 255 : 0; }
            x++;
        }
        if (t->hs && !ohs) { x = 0; px = 0; y++; lines++; }
        if (t->vs && !ovs) { y = 0; done = fb; fields++; }
        ohs = t->hs; ovs = t->vs;
        if (t->late) late++;
        if (trace && t->fetch) fprintf(trace, "%ld %04x\n", n, t->addr);
        t->clk = 1; t->eval();
        if (n % 739 == 0) fputc(t->sound ? 160 : 96, snd);
        if (n % 64 == 0) fputc(t->tape_out, lvl);
        if (t->sound != ob) { ob = t->sound; beeps++; }
        if (t->playing != play) { play = t->playing; printf("%.3f tape %d\n", n / (double)CLK, play); }
    }
    printf("fields %ld lines %ld late %ld sound edges %ld\n", fields, lines, late, beeps);
    FILE *f = fopen((out + ".ppm").c_str(), "wb");
    fprintf(f, "P6\n%d %d\n255\n", W, H); fwrite(done.data(), 1, done.size(), f); fclose(f);
    fclose(snd); fclose(lvl);
    if (trace) fclose(trace);
}
