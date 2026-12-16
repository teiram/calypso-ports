// Vtb seconds prefix 'keys' [tape]
// Keys from the 2nd second, as on a US keyboard: | = ENTER, ~ = 1 s wait, ^ = Esc (Break), \ = file loaded again.
// Writes prefix.ppm, the last frame, and prefix.snd, the tape output and the DAC at 48 kHz.
// FAST=ms types a key each so many ms, and releases each one when the next is already down.
// CYCLES=1 lists the cycles of each opcode, BYTES=1 the bytes that the ROM reads from the tape.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

static const long CLK = 48285714;

int main(int argc, char **argv) {
    double seconds = atof(argv[1]);
    std::string out = argv[2], keys = argv[3];
    std::vector<unsigned char> tape;
    if (argc > 4) { FILE *f = fopen(argv[4], "rb"); for (int c; (c = fgetc(f)) != EOF;) tape.push_back(c); fclose(f); }
    std::map<char, int> scan = {{'a',0x1c},{'b',0x32},{'c',0x21},{'d',0x23},{'e',0x24},{'f',0x2b},{'g',0x34},{'h',0x33},{'i',0x43},{'j',0x3b},
        {'k',0x42},{'l',0x4b},{'m',0x3a},{'n',0x31},{'o',0x44},{'p',0x4d},{'q',0x15},{'r',0x2d},{'s',0x1b},{'t',0x2c},{'u',0x3c},{'v',0x2a},
        {'w',0x1d},{'x',0x22},{'y',0x35},{'z',0x1a},{'0',0x45},{'1',0x16},{'2',0x1e},{'3',0x26},{'4',0x25},{'5',0x2e},{'6',0x36},{'7',0x3d},
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a},{'[',0x54},{']',0x5b},{'^',0x76}};
    std::map<char, char> shifted = {{'!','1'},{'@','2'},{'#','3'},{'$','4'},{'%','5'},{'&','7'},{'*','8'},{'(','9'},{')','0'},{'_','-'},{'+','='},{':',';'},{'"','\''},{'<',','},{'>','.'},{'?','/'}};
    Vtb *t = new Vtb;
    t->reset = 1;
    FILE *snd = fopen((out + ".snd").c_str(), "wb");
    bool cycles = getenv("CYCLES"), bytes = getenv("BYTES");
    long got = 0, fast = getenv("FAST") ? atol(getenv("FAST")) : 0;
    std::map<int, std::map<int, long>> table; int op = -1, n_cyc = 0;
    const int W = 384, H = 262;
    std::vector<unsigned char> fb(W * H * 3), done(W * H * 3);
    int x = 0, y = 0; bool ohs = true, ovs = true, om = false;
    size_t key = 0, dl = 0; long key_t = 2 * CLK; int step = 0;
    long fields = 0, lines = 0;
    for (long n = 0; n < (long)(seconds * CLK); n++) {
        if (n == 5000) t->reset = 0;
        // a byte every 16 clocks
        t->dl_wr = 0;
        if (n >= 10000 && dl < tape.size()) {
            t->download = 1;
            if (n >= 11000 && n % 16 == 0) { t->dl_wr = 1; t->dl_data = tape[dl++]; }
        } else if (n % 4096 == 0) t->download = 0;
        t->key_strobe = 0;
        if (fast) {
            // pressed at k periods, released 1.4 periods later, shift around its key
            long T = fast * (CLK / 1000), m = n - 2 * CLK;
            for (int k = 0; k < (int)keys.size() && m >= 0; k++) {
                char c = keys[k]; bool sh = shifted.count(c); int code = scan[sh ? shifted[c] : c];
                int e = -1; bool dn = false;
                if (sh && m == k * T - T / 4) { e = 0x12; dn = true; }
                if (m == k * T) { e = code; dn = true; }
                if (sh && m == k * T + T / 3) e = 0x12;
                if (m == k * T + T * 7 / 5 + 7) e = code;
                if (e >= 0) { t->key_strobe = 1; t->key_pressed = dn; t->key_code = e; }
            }
        }
        if (!fast && n >= key_t && key < keys.size()) {
            char c = keys[key];
            if (c == '~') { key++; key_t = n + CLK; }
            else {
                bool sh = shifted.count(c);
                int code = scan[sh ? shifted[c] : c];
                // shift, key, key up, shift up
                bool skip = (step == 0 || step == 3) && !sh;
                if (!skip) { t->key_strobe = 1; t->key_pressed = step < 2; t->key_code = step == 0 || step == 3 ? 0x12 : code; }
                key_t = n + (skip ? 1 : c == '|' && step == 2 ? CLK / 2 : CLK / 16);
                if (++step == 4) { step = 0; key++; }
            }
        }
        t->clk = 0; t->eval();
        bool cpu = t->cpu_cen, cen = t->cen, fetch = t->fetch; int opcode = t->opcode;
        bool ce = t->ce_pix;
        if (ce) {
            if (x < W && y < H) { unsigned char *p = &fb[(y * W + x) * 3]; p[0] = t->r ? 255 : 0; p[1] = t->g ? 255 : 0; p[2] = t->b ? 255 : 0; }
            x++;
            if (!t->hs && ohs) { x = 0; y++; lines++; }
            if (!t->vs && ovs) { y = 0; done = fb; fields++; }
            ohs = t->hs; ovs = t->vs;
        }
        t->clk = 1; t->eval();
        if (cen && cycles) {
            n_cyc++;
            if (cpu && fetch) { if (op >= 0) table[op][n_cyc]++; op = opcode; n_cyc = 0; }
        }
        if (bytes && cpu && fetch && t->addr == 0xf792) { printf("%02x%s", t->acca, ++got % 32 ? " " : "\n"); }
        if (n % 1006 == 0) fputc(t->motor ? (t->tape_out ? 64 : -64) : t->dac * 4 - 64, snd);
        if (t->motor != om) { om = t->motor; printf("%.3f motor %d\n", n / (double)CLK, om); }
    }
    printf("fields %ld lines %ld\n", fields, lines);
    for (auto &o : table) { printf("op %02x", o.first); for (auto &c : o.second) printf(" %dx%ld", c.first, c.second); printf("\n"); }
    FILE *f = fopen((out + ".ppm").c_str(), "wb");
    fprintf(f, "P6\n%d %d\n255\n", W, H); fwrite(done.data(), 1, done.size(), f); fclose(f);
    fclose(snd);
}
