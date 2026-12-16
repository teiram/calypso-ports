// Vtb seconds out.ppm 'keys' [program]
// The disks are in DISK0 to DISK3, written only in memory and left in diskN.out if they change. SD_US is the
// time the card takes for each block, 1000 by default.
// Keys from 0.1 s: < and > = Control-F1, ! = Control-F2, | = ENTER, ~ = 0.5 s wait, $x = hold x until the end.
// Prints what goes to the terminal and writes the last frame.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>

int main(int argc, char **argv) {
    const long CLK = 36000000;
    double seconds = atof(argv[1]);
    std::string keys = argv[3];
    std::vector<unsigned char> prog;
    if (argc > 4) { FILE *f = fopen(argv[4], "rb"); for (int c; (c = fgetc(f)) != EOF;) prog.push_back(c); fclose(f); }
    std::map<char, int> scan = {{'a',0x1c},{'b',0x32},{'c',0x21},{'d',0x23},{'e',0x24},{'f',0x2b},{'g',0x34},{'h',0x33},{'i',0x43},{'j',0x3b},
        {'k',0x42},{'l',0x4b},{'m',0x3a},{'n',0x31},{'o',0x44},{'p',0x4d},{'q',0x15},{'r',0x2d},{'s',0x1b},{'t',0x2c},{'u',0x3c},{'v',0x2a},
        {'w',0x1d},{'x',0x22},{'y',0x35},{'z',0x1a},{'0',0x45},{'1',0x16},{'2',0x1e},{'3',0x26},{'4',0x25},{'5',0x2e},{'6',0x36},{'7',0x3d},
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a},{'[',0x54},{']',0x5b}};
    std::map<char, char> shifted = {{'*','8'},{'(','9'},{')','0'},{'+','='},{':',';'},{'"','\''},{'?','/'}};
    struct Ev { long t; int code; bool down; };
    std::vector<Ev> ev; long t0 = CLK / 10, G = CLK / 25;
    for (size_t i = 0; i < keys.size(); i++) {
        char c = keys[i];
        if (c == '~') { t0 += CLK / 2; continue; }
        if (c == '$') { ev.push_back({t0, scan[keys[++i]], true}); t0 += G; continue; }
        int mod = 0, code;
        if (c == '<' || c == '>') { mod = 0x14; code = 0x05; }
        else if (c == '!') { mod = 0x14; code = 0x06; }
        else if (shifted.count(c)) { mod = 0x12; code = scan[shifted[c]]; }
        else if (c >= 'A' && c <= 'Z') { mod = 0x12; code = scan[c + 32]; }
        else code = scan[c];
        if (mod) ev.push_back({t0, mod, true});
        ev.push_back({t0 + 1000, code, true});
        ev.push_back({t0 + G, code, false});
        if (mod) ev.push_back({t0 + G + 1000, mod, false});
        t0 += 2 * G;
        if (c == '|') t0 += 4 * G;
    }
    Vtb *t = new Vtb;
    t->reset = t->por = 1;
    std::vector<unsigned char> disk[4]; bool changed[4] = {};
    for (int i = 0; i < 4; i++) if (const char *n = getenv(("DISK" + std::to_string(i)).c_str())) {
        FILE *f = fopen(n, "rb"); for (int c; (c = fgetc(f)) != EOF;) disk[i].push_back(c); fclose(f);
    }
    long latency = 36 * (getenv("SD_US") ? atol(getenv("SD_US")) : 1000), sd_t = -1, lba = 0, nrd = 0, nwr = 0; int dr = 0; bool sdw = false;
    const int W = 1024, H = 625;
    std::vector<unsigned char> fb(W * H * 3), done;
    int x = 0, y = 0; bool ohs = false, ovs = false;
    size_t e = 0;
    for (long n = 0; n < (long)(seconds * CLK); n++) {
        t->load_we = n < (long)prog.size();
        if (t->load_we) { t->load_addr = n; t->load_data = prog[n]; }
        if (n == 100) t->por = 0;
        if (n == 70000) t->reset = 0;
        for (int i = 0; i < 4; i++) if (disk[i].size() && n == 1000 + i * 1000) { t->img_mounted = 1 << i; t->img_size = disk[i].size(); }
        if (n % 1000 == 500) t->img_mounted = 0;
        // blocks with the sequence of user_io
        t->sd_buff_wr = 0;
        if (sd_t < 0 && !t->sd_ack && (t->sd_rd || t->sd_wr)) {
            sdw = t->sd_wr; int m = t->sd_rd | t->sd_wr; dr = m & 1 ? 0 : m & 2 ? 1 : m & 4 ? 2 : 3; lba = t->sd_lba; sd_t = 0; (sdw ? nwr : nrd)++;
        } else if (sd_t >= 0) {
            long b = ++sd_t - latency;
            if (b == 0) { t->sd_ack = 1; t->sd_buff_addr = 0; }
            if (b >= 10 && b < 10 + 512 * 12) {
                int i = (b - 10) / 12, p = (b - 10) % 12; size_t a = lba * 512 + i;
                if (!sdw) { if (p == 0) { t->sd_buff_wr = 1; t->sd_buff_dout = a < disk[dr].size() ? disk[dr][a] : 0; } if (p == 1 && i < 511) t->sd_buff_addr = i + 1; }
                else { if (p == 8 && a < disk[dr].size()) { if (disk[dr][a] != t->sd_buff_din) changed[dr] = true; disk[dr][a] = t->sd_buff_din; } if (p == 9 && i < 511) t->sd_buff_addr = i + 1; }
            }
            if (b == 10 + 512 * 12 + 30) { t->sd_ack = 0; t->sd_buff_addr = 0; sd_t = -1; }
        }
        t->key_strobe = 0;
        if (e < ev.size() && n >= ev[e].t) { t->key_strobe = 1; t->key_code = ev[e].code; t->key_pressed = ev[e].down; e++; }
        t->clk = 0; t->eval();
        if (t->serial_strobe) putchar(t->serial_out == 13 ? 0 : t->serial_out);
        if (x < W && y < H) { unsigned char *p = &fb[(y * W + x) * 3]; bool bl = t->hblank || t->vblank; p[0] = bl ? 60 : (t->rgb >> 8) * 17; p[1] = bl ? 0 : (t->rgb >> 4 & 15) * 17; p[2] = bl ? 60 : (t->rgb & 15) * 17; }
        x++;
        if (t->hsync && !ohs) { x = 0; y++; }
        if (t->vsync && !ovs) { y = 0; done = fb; }
        ohs = t->hsync; ovs = t->vsync;
        t->clk = 1; t->eval();
    }
    FILE *f = fopen(argv[2], "wb");
    fprintf(f, "P6\n%d %d\n255\n", W, H); fwrite(done.data(), 1, done.size(), f); fclose(f);
    printf("\nblocks read %ld, written %ld\n", nrd, nwr);
    for (int i = 0; i < 4; i++) if (changed[i]) {
        std::string o = "disk" + std::to_string(i) + ".out"; FILE *f = fopen(o.c_str(), "wb"); fwrite(disk[i].data(), 1, disk[i].size(), f); fclose(f);
        printf("%s written\n", o.c_str());
    }
}
