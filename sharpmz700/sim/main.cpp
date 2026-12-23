// Vtb seconds prefix 'keys'
// Keys from the 1st second, as on a US keyboard: | = Enter, ~ = 1 s wait, ^ = Shift and Esc (BREAK).
// TAPE=file loads a MZF, LINE=file the levels of another run (its .lvl), PCG=1 adds the PCG-700,
// JOY=bits moves the first joystick (button 2, button 1, up, down, left, right),
// QD=file connects the Quick Disk with that disk, QDOUT=file saves it at the end, ` waits for the
// motor of the drive to stop, Ctrl-E is F5, Ctrl-F F1, Ctrl-R F6, Ctrl-P F7 and Ctrl-Q F8. TEXT=1 prints the screen. A tab changes the disk for the one in QD2.
// FD=file and FD2=file are the floppy disks, FDOUT=file saves the first one, SLOW=1 is their original speed.
// MODEL=1 is the Japanese MZ-700 and 2 the MZ-1500. TRACE=file lists the fetches. Writes prefix.ppm, the last frame, prefix.snd, the sound at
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
    std::map<char, int> scan = {{'\x01',0x76},{'\x05',0x03},{'\x06',0x05},{'\x10',0x83},{'\x11',0x0a},{'\x12',0x0b},{'a',0x1c},{'b',0x32},{'c',0x21},{'d',0x23},{'e',0x24},{'f',0x2b},{'g',0x34},{'h',0x33},{'i',0x43},{'j',0x3b},
        {'k',0x42},{'l',0x4b},{'m',0x3a},{'n',0x31},{'o',0x44},{'p',0x4d},{'q',0x15},{'r',0x2d},{'s',0x1b},{'t',0x2c},{'u',0x3c},{'v',0x2a},
        {'w',0x1d},{'x',0x22},{'y',0x35},{'z',0x1a},{'0',0x45},{'1',0x16},{'2',0x1e},{'3',0x26},{'4',0x25},{'5',0x2e},{'6',0x36},{'7',0x3d},
        {'8',0x3e},{'9',0x46},{' ',0x29},{'|',0x5a},{'-',0x4e},{'=',0x55},{';',0x4c},{'\'',0x52},{',',0x41},{'.',0x49},{'/',0x4a},{'[',0x54},{']',0x5b},{'\\',0x5d}};
    std::map<char, char> shifted = {{'^','\x01'},{'!','1'},{'@','2'},{'#','3'},{'$','4'},{'%','5'},{'&','7'},{'*','8'},{'(','9'},{')','0'},{'_','-'},{'+','='},{':',';'},{'"','\''},{'<',','},{'>','.'},{'?','/'},{'{','['},{'}',']'}};
    Vtb *t = new Vtb;
    t->reset = 1;
    t->line_on = !line.empty();
    t->pcg_on = getenv("PCG") != nullptr;
    t->model = getenv("MODEL") ? atoi(getenv("MODEL")) : 0; const int dot = t->model ? 5 : 4;
    std::vector<unsigned char> qd = load("QD"); t->qd_on = !qd.empty(); qd.resize(81920);
    std::vector<unsigned char> qd2 = load("QD2"); qd2.resize(81920); long change = 0;
    std::vector<unsigned char> fd[2] = {load("FD"), load("FD2")}; t->fd_fast = !getenv("SLOW"); int slot = 0;
    auto image = [&](int k) -> std::vector<unsigned char> & { return k ? fd[k - 1] : qd; };
    t->sd_ack = 0; int st = 0, sc = 0, bi = 0; long reads = 0, writes = 0, stopped = 0;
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
        // io controller: 3 ms, then a byte every 28 clocks
        t->qd_mounted = t->qd_on && ((n > 1000 && n < 2000) || (change && n > change + 1000 && n < change + 2000)); t->sd_buff_wr = 0;
        t->fd_mounted = 0;
        for (int k = 0; k < 2; k++) if (!fd[k].empty() && n > 2000 + k * 200000 && n < 3000 + k * 200000) { t->fd_mounted = 1 << k; t->fd_size = fd[k].size(); }
        switch (st) {
        case 0: if (t->sd_rd | t->sd_wr) { int b = t->sd_rd | t->sd_wr; slot = b == 1 ? 0 : b == 2 ? 1 : 2; st = t->sd_rd ? 1 : 3; sc = CLK / 330; } break;
        case 1: if (--sc == 0) { t->sd_ack = 1; t->sd_buff_addr = 0; bi = 0; sc = 28; st = 2; reads++; } break;
        case 2: if (--sc == 14) { size_t a = t->sd_lba * 512 + bi; auto &im = image(slot); t->sd_buff_dout = a < im.size() ? im[a] : 0; t->sd_buff_wr = 1; }
                else if (sc == 0) { if (++bi == 512) { t->sd_ack = 0; st = 5; sc = 500; } else { t->sd_buff_addr = bi; sc = 28; } } break;
        case 3: if (--sc == 0) { t->sd_ack = 1; t->sd_buff_addr = 0; bi = 0; sc = 28; st = 4; writes++; } break;
        case 4: if (--sc == 0) { { size_t a = t->sd_lba * 512 + bi; auto &im = image(slot); if (a < im.size()) im[a] = t->sd_buff_din; } if (++bi == 512) { t->sd_ack = 0; st = 5; sc = 500; } else { t->sd_buff_addr = bi; sc = 28; } } break;
        case 5: if (--sc == 0) st = 0; break;
        }
        if (t->qd_motor) stopped = n;
        if (n >= key_t && key < keys.size()) {
            char c = keys[key];
            if (c == '~') { key++; key_t = n + CLK; }
            else if (c == '\t') { key++; key_t = n + CLK / 2; qd = qd2; change = n; }
            else if (c == '`') { if (stopped && n > stopped + CLK / 4) { key++; } key_t = n + 1000; }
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
        if (++px == dot) {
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
        if (n % 739 == 0) fputc(96 + (t->sound ? 48 : 0) + (t->psg_l + t->psg_r) / 300, snd);
        if (n % 64 == 0) fputc(t->tape_out, lvl);
        if (t->sound != ob) { ob = t->sound; beeps++; }
        if (t->playing != play) { play = t->playing; printf("%.3f tape %d\n", n / (double)CLK, play); }
    }
    printf("fields %ld lines %ld late %ld sound edges %ld\n", fields, lines, late, beeps);
    if (getenv("FDOUT")) { FILE *o = fopen(getenv("FDOUT"), "wb"); fwrite(fd[0].data(), 1, fd[0].size(), o); fclose(o); }
    if (t->qd_on || !fd[0].empty()) printf("disks: %ld blocks read, %ld written, motor %d\n", reads, writes, t->qd_motor);
    if (getenv("QDOUT")) { FILE *o = fopen(getenv("QDOUT"), "wb"); fwrite(qd.data(), 1, qd.size(), o); fclose(o); }
    if (getenv("TEXT")) for (int r = 0; r < 25; r++) {
        std::string l;
        for (int c = 0; c < 40; c++) {
            t->text_addr = r * 40 + c; t->eval(); int d = t->text;
            const char *sym = " ABCDEFGHIJKLMNOPQRSTUVWXYZ";
            l += d <= 26 ? sym[d] : d >= 0x20 && d < 0x2a ? '0' + d - 0x20 : d == 0x2a ? '-' : d == 0x2b ? '=' : d == 0x2c ? ';' : d == 0x2d ? '/' : d == 0x2e ? '.' : d == 0x2f ? ',' : d == 0x4f ? ':' : d == 0x49 ? '?' : d == 0x6b ? '*' : d == 0x6a ? '+' : d == 0x68 ? '(' : d == 0x69 ? ')' : d == 0x62 ? '"' : d == 0x61 ? '!' : d >= 0x81 && d <= 0x9a ? 'a' + d - 0x81 : '#';
        }
        while (!l.empty() && l.back() == ' ') l.pop_back();
        if (!l.empty()) printf("%2d|%s\n", r, l.c_str());
    }
    FILE *f = fopen((out + ".ppm").c_str(), "wb");
    fprintf(f, "P6\n%d %d\n255\n", W, H); fwrite(done.data(), 1, done.size(), f); fclose(f);
    fclose(snd); fclose(lvl);
    if (trace) fclose(trace);
}
