// Vtb seconds prefix 'keys'
// Keys from the 1st second, as on a US keyboard: | = Enter, ~ = 1 s wait, ^ = Shift and Esc (BREAK),
// U, D, L and R = cursor keys.
// TAPE=file loads a MZF, LINE=file the levels of another run (its .lvl), DISK0=file and DISK1=file
// mount an image, SLOW=1 is the original speed, and OUT0=file and OUT1=file save it at the end.
// TRACE=file lists the fetches. Writes prefix.ppm, the last frame, prefix_N.ppm, the
// one at each second, prefix.snd, the sound at
// 48 kHz, prefix_vga.ppm, the frame for the monitor, and prefix.lvl, the level of the tape output every 64 clocks.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

static const long CLK = 32000000;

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
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a},{'[',0x54},{']',0x5b},{'\\',0x5d},{'`',0x0e},{'U',0x175},{'D',0x172},{'L',0x16b},{'R',0x174}};
    std::map<char, char> shifted = {{'^','\x01'},{'!','1'},{'@','2'},{'#','3'},{'$','4'},{'%','5'},{'&','7'},{'*','8'},{'(','9'},{')','0'},{'_','-'},{'+','='},{':',';'},{'"','\''},{'<',','},{'>','.'},{'?','/'},{'{','['},{'}',']'}};
    Vtb *t = new Vtb;
    t->reset = 1;
    // M=2 is the MZ-2000 and M=3 its color output
    int model = getenv("M") ? atoi(getenv("M")) : 1;
    bool mono = model != 3;
    t->mz2000 = model > 1;
    t->line_on = !line.empty();
    std::vector<unsigned char> disk[2] = {load("DISK0"), load("DISK1")};
    long blocks_rd = 0, blocks_wr = 0; int sd_state = 0, sd_drive = 0; long sd_t = 0, sd_base = 0; bool sd_write = false;
    FILE *snd = fopen((out + ".snd").c_str(), "wb"), *lvl = fopen((out + ".lvl").c_str(), "wb");
    FILE *trace = getenv("TRACE") ? fopen(getenv("TRACE"), "w") : nullptr;
    const int W = 1024, H = 260;
    std::vector<unsigned char> fb(W * H * 3), done(W * H * 3);
    int x = 0, y = 0, px = 0; bool ohs = true, ovs = true, play = false, ob = false;
    size_t key = 0, p2 = 0; long key_t = CLK; int step = 0;
    std::vector<unsigned short> vf(800 * 520), vd(800 * 520); int vx = 0, vy = 0, vw = 0, vh = 0, acc = 0; bool vhs = true, vvs = true;
    t->fd_fast = !getenv("SLOW");
    long fields = 0, lines = 0, late = 0, beeps = 0;
    auto save = [&](std::string name) {
        FILE *f = fopen((name + ".ppm").c_str(), "wb");
        fprintf(f, "P6\n%d %d\n255\n", W, H); fwrite(done.data(), 1, done.size(), f); fclose(f);
    };
    for (long n = 0; n < (long)(seconds * CLK); n++) {
        t->dl_wr = 0;
        // a byte every 20 clocks
        t->load_tape = n > 20000 && (p2 < tape.size() || (!tape.empty() && n < 20200)); // the SDRAM has started
        if (n > 20200 && n % 20 == 0) {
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
                if (!skip) { t->key_strobe = 1; t->key_pressed = step < 2; int k = step == 0 || step == 3 ? 0x12 : scan[sh ? shifted[c] : c]; t->key_code = k & 0xff; t->key_extended = k >> 8; }
                key_t = n + (skip ? 1 : CLK / 16);
                if (++step == 4) { step = 0; key++; }
            }
        }
        if (!line.empty()) t->line_in = (size_t)(n / 64) < line.size() ? line[n / 64] : 0;
        t->img_mounted = 0;
        for (int d = 0; d < 2; d++)
            if (!disk[d].empty() && n >= 10000 + d * 1000 && n < 10010 + d * 1000) { t->img_mounted = 1 << d; t->img_bytes = disk[d].size(); }
        t->sd_buff_wr = 0;
        if (sd_state == 0 && (t->sd_rd || t->sd_wr)) {
            sd_state = 1; sd_t = n + 3000; sd_drive = t->sd_sel; sd_write = t->sd_wr; sd_base = (long)t->sd_lba * 512;
            (sd_write ? blocks_wr : blocks_rd)++;
        } else if (sd_state == 1 && n >= sd_t) {
            t->sd_ack = 1; t->sd_buff_addr = 0; sd_state = 2; sd_t = n + 100;
        } else if (sd_state == 2 && n >= sd_t) {
            // a byte every 16 clocks
            int k = (n - sd_t) % 16, b = (n - sd_t) / 16;
            if (b < 512) {
                if (k == 0) t->sd_buff_addr = b;
                std::vector<unsigned char> &v = disk[sd_drive];
                if (k == 4 && !sd_write) { t->sd_buff_dout = sd_base + b < (long)v.size() ? v[sd_base + b] : 0; t->sd_buff_wr = 1; }
                if (k == 8 && sd_write && sd_base + b < (long)v.size()) v[sd_base + b] = t->sd_buff_din;
            } else if (b == 520) { t->sd_ack = 0; sd_state = 3; sd_t = n + 200; }
        } else if (sd_state == 3 && n >= sd_t) sd_state = 0;
        bool pixel = (acc += 25) >= 32;
        if (pixel) acc -= 32;
        t->clk_sdram = 1; t->clk = 0; t->clk_pixel = pixel; t->eval(); t->clk_sdram = 0; t->clk_pixel = 0; t->eval();
        if (pixel) {
            if (!t->vga_hs && vhs) { vw = vx; vx = 0; vy++; }
            if (!t->vga_vs && vvs) { vh = vy; vy = 0; vd = vf; }
            vhs = t->vga_hs; vvs = t->vga_vs;
            if (vx < 800 && vy < 520) vf[vy * 800 + vx] = t->vga;
            vx++;
        }
        if (++px == 2) {
            px = 0;
            if (x < W && y < H) { unsigned char *p = &fb[(y * W + x) * 3]; if (mono) p[0] = p[1] = p[2] = t->pixel ? 255 : 0; else { p[0] = t->color & 2 ? 255 : 0; p[1] = t->color & 4 ? 255 : 0; p[2] = t->color & 1 ? 255 : 0; } }
            x++;
        }
        if (t->hs && !ohs) { x = 0; px = 0; y++; lines++; }
        if (t->vs && !ovs) { y = 0; done = fb; fields++; }
        ohs = t->hs; ovs = t->vs;
        if (t->late && n > CLK / 1000) late++; // the SDRAM needs 250 us to start
        if (trace && t->fetch) fprintf(trace, "%ld %04x\n", n, t->addr);
        if (n % CLK == CLK - 1) save(out + "_" + std::to_string(n / CLK + 1));
        t->clk_sdram = 1; t->clk = 1; t->eval(); t->clk_sdram = 0; t->eval();
        if (n % 667 == 0) fputc(t->sound ? 160 : 96, snd);
        if (n % 64 == 0) fputc(t->tape_out, lvl);
        if (t->sound != ob) { ob = t->sound; beeps++; }
        if (t->playing != play) { play = t->playing; printf("%.3f tape %d\n", n / (double)CLK, play); }
    }
    printf("blocks read %ld written %ld\n", blocks_rd, blocks_wr);
    for (int d = 0; d < 2; d++)
        if (const char *o = getenv(d ? "OUT1" : "OUT0")) { FILE *g = fopen(o, "wb"); fwrite(disk[d].data(), 1, disk[d].size(), g); fclose(g); }
    printf("%s", t->broken ? "SDRAM TIMING BROKEN\n" : "");
    printf("fields %ld lines %ld late %ld sound edges %ld\n", fields, lines, late, beeps);
    save(out);
    printf("monitor %d x %d\n", vw, vh);
    FILE *vga = fopen((out + "_vga.ppm").c_str(), "wb");
    fprintf(vga, "P6\n800 520\n255\n");
    for (unsigned short c : vd) { fputc((c >> 8 & 15) * 17, vga); fputc((c >> 4 & 15) * 17, vga); fputc((c & 15) * 17, vga); }
    fclose(vga);
    fclose(snd); fclose(lvl);
    if (trace) fclose(trace);
}
