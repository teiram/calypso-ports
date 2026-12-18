// Vtb seconds prefix 'keys'
// Keys from the 1st second, as on a US keyboard: | = Enter, ~ = 1 s wait, ^ = Control with the
// key that follows, U, D, L and R = cursor keys.
// DISK0=file and DISK1=file mount an image, OUT0=file and OUT1=file save it at the end.
// ROM=file loads the characters of the MultiFont card. FAST=1 is the fast disk. HASCI=1 selects that keyboard, and GLOW=1 turns on the persistence. SHOT=s saves each frame from then. RESET=s presses Reset then, for 0.1 s. TRACE=file lists the fetches, and IO=file the ports from FROM=s.
// Writes prefix.pgm, the last frame, prefix_N.pgm, the one at each second, and prefix.snd, the
// sound at 48 kHz.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>

static const long CLK = 32000000;

static std::vector<unsigned char> load(const char *env) {
    std::vector<unsigned char> d;
    if (const char *n = getenv(env)) {
        FILE *f = fopen(n, "rb");
        if (!f) { perror(n); exit(1); }
        for (int c; (c = fgetc(f)) != EOF;) d.push_back(c);
        fclose(f);
    }
    return d;
}

int main(int argc, char **argv) {
    double seconds = atof(argv[1]);
    std::string out = argv[2], keys = argc > 3 ? argv[3] : "";
    std::map<char, int> scan = {{'\x01',0x76},{'a',0x1c},{'b',0x32},{'c',0x21},{'d',0x23},{'e',0x24},{'f',0x2b},{'g',0x34},{'h',0x33},{'i',0x43},{'j',0x3b},
        {'k',0x42},{'l',0x4b},{'m',0x3a},{'n',0x31},{'o',0x44},{'p',0x4d},{'q',0x15},{'r',0x2d},{'s',0x1b},{'t',0x2c},{'u',0x3c},{'v',0x2a},
        {'w',0x1d},{'x',0x22},{'y',0x35},{'z',0x1a},{'0',0x45},{'1',0x16},{'2',0x1e},{'3',0x26},{'4',0x25},{'5',0x2e},{'6',0x36},{'7',0x3d},
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a},{'[',0x54},{']',0x5b},{'\\',0x5d},{'`',0x0e},{'U',0x175},{'D',0x172},{'L',0x16b},{'R',0x174}};
    std::map<char, char> shifted = {{'!','1'},{'@','2'},{'#','3'},{'$','4'},{'%','5'},{'&','7'},{'*','8'},{'(','9'},{')','0'},{'_','-'},{'+','='},{':',';'},{'"','\''},{'<',','},{'>','.'},{'?','/'},{'{','['},{'}',']'}};
    Vtb *t = new Vtb;
    t->reset = 1;
    t->hasci = getenv("HASCI") != nullptr;
    t->fast_disk = getenv("FAST") != nullptr;
    t->persistence = getenv("GLOW") != nullptr;
    std::vector<unsigned char> rom = load("ROM");
    t->has_multifont = !rom.empty();
    t->host_time = 0x0005261218103000; // 18-12-2026 10:30:00, Friday
    std::vector<unsigned char> disk[2] = {load("DISK0"), load("DISK1")};
    long blocks_rd = 0, blocks_wr = 0; int sd_state = 0, sd_drive = 0; long sd_t = 0, sd_base = 0; bool sd_write = false;
    FILE *snd = fopen((out + ".snd").c_str(), "wb");
    FILE *trace = getenv("TRACE") ? fopen(getenv("TRACE"), "w") : nullptr, *io = getenv("IO") ? fopen(getenv("IO"), "w") : nullptr;
    long from = getenv("FROM") ? (long)(atof(getenv("FROM")) * CLK) : 0;
    const int W = 640, H = 400;
    long again = getenv("RESET") ? (long)(atof(getenv("RESET")) * CLK) : 0;
    long shot = getenv("SHOT") ? (long)(atof(getenv("SHOT")) * CLK) : 0;
    std::vector<unsigned char> fb(W * H), done(W * H);
    int x = 0, y = 0; bool ohb = true, ovb = true; int acc = 0;
    size_t key = 0; long key_t = CLK; int step = 0; bool ctrl = false;
    long frames = 0, late = 0, irqs = 0;
    auto save = [&](std::string name) {
        FILE *f = fopen((name + ".pgm").c_str(), "wb");
        fprintf(f, "P5\n%d %d\n255\n", W, H); fwrite(done.data(), 1, done.size(), f); fclose(f);
    };
    for (long n = 0; n < (long)(seconds * CLK); n++) {
        t->load_wr = 0;
        if (n >= 10000 && n < 10000 + 20 * (long)rom.size() && n % 20 == 0) { t->load_wr = 1; t->load_addr = (n - 10000) / 20; t->load_din = rom[(n - 10000) / 20]; }
        if (n > 20000 + 20 * (long)rom.size()) t->reset = 0;
        if (again) t->reset |= n >= again && n < again + CLK / 10;
        if (again && n == again + CLK / 10) t->reset = 0;
        t->key_strobe = 0;
        if (n >= key_t && key < keys.size()) {
            char c = keys[key];
            if (c == '~') { key++; key_t = n + CLK; }
            else if (c == '^' && !ctrl) { ctrl = true; key++; }
            else {
                bool mod = ctrl || shifted.count(c);
                // shift, key, key up, shift up
                bool skip = (step == 0 || step == 3) && !mod;
                if (!skip) { t->key_strobe = 1; t->key_pressed = step < 2; int k = step == 0 || step == 3 ? (ctrl ? 0x14 : 0x12) : scan[shifted.count(c) ? shifted[c] : c]; t->key_code = k & 0xff; t->key_extended = k >> 8; }
                key_t = n + (skip ? 1 : CLK / 20);
                if (++step == 4) { step = 0; key++; ctrl = false; }
            }
        }
        t->img_mounted = 0;
        for (int d = 0; d < 2; d++)
            if (!disk[d].empty() && n >= 30000 + 20 * (long)rom.size() + d * 1000 && n < 30010 + 20 * (long)rom.size() + d * 1000) { t->img_mounted = 1 << d; t->img_bytes = disk[d].size(); }
        t->sd_buff_wr = 0;
        if (sd_state == 0 && (t->sd_rd || t->sd_wr)) {
            sd_state = 1; sd_t = n + 3000; sd_drive = ((t->sd_rd | t->sd_wr) & 1) ? 0 : 1; sd_write = t->sd_wr; sd_base = (long)t->sd_lba * 512;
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
        acc += 15; // 25.26 MHz = 32 * 15 / 19
        bool vid = acc >= 19;
        if (vid) {
            acc -= 19;
            if (!t->hb && !t->vb && x < W && y < H) fb[y * W + x++] = t->level * 17;
            if (t->hb && !ohb && !t->vb) { x = 0; y++; }
            if (t->vb && !ovb) { x = y = 0; done = fb; frames++; if (shot && n >= shot) save(out + "_f" + std::to_string(frames)); }
            ohb = t->hb; ovb = t->vb;
        }
        t->clk_sdram = 1; t->clk = 0; t->clk_vid = vid; t->eval(); t->clk_sdram = 0; t->clk_vid = 0; t->eval();
        if (t->late && n > 40000) late++;
        if (t->irq) irqs++;
        if (trace && n >= from && t->fetch) fprintf(trace, "%ld %04x\n", n, t->addr);
        if (io && n >= from && (t->io_wr || t->io_rd)) fprintf(io, "%.6f %c %02x %02x\n", n / (double)CLK, t->io_wr ? 'w' : 'r', t->io_addr, t->io_data);
        if (n % CLK == CLK - 1) save(out + "_" + std::to_string(n / CLK + 1));
        t->clk_sdram = 1; t->clk = 1; t->eval(); t->clk_sdram = 0; t->eval();
        if (n % 667 == 0) fputc(t->sound ? 160 : 96, snd);
    }
    printf("blocks read %ld written %ld\n", blocks_rd, blocks_wr);
    for (int d = 0; d < 2; d++)
        if (const char *o = getenv(d ? "OUT1" : "OUT0")) { FILE *g = fopen(o, "wb"); fwrite(disk[d].data(), 1, disk[d].size(), g); fclose(g); }
    printf("%sframes %ld late %ld interrupts %ld\n", t->broken ? "SDRAM TIMING BROKEN\n" : "", frames, late, irqs);
    save(out);
    fclose(snd);
    if (trace) fclose(trace);
    if (io) fclose(io);
}
