// FM-7 system simulation. Options:
//   --rom FILE --tape FILE --disk FILE --disk1 FILE --fm8 --set1 --boot N --turbo
//   --record FILE  (cassette output to a T77)
//   --frames N --shot N[,N...] --key FRAME:TEXT   (| = RETURN)
#include "Vtb_sys.h"
#include "verilated.h"
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <map>
#include <set>
#include <cstdlib>
typedef std::vector<unsigned char> Buf;
static Buf load(const char *f) {
    Buf b; FILE *p = fopen(f, "rb"); if (!p) { perror(f); exit(1); }
    int c; while ((c = fgetc(p)) != EOF) b.push_back(c); fclose(p); return b;
}
static Vtb_sys *t;
static unsigned long long clks = 0;
static void tick() {            // one 48 MHz clock, two of 96 MHz
    t->clk = 1; t->clk_ram = 1; t->eval();
    t->clk_ram = 0; t->eval();
    t->clk_ram = 1; t->clk = 0; t->eval();
    t->clk_ram = 0; t->eval();
    clks++;
}
struct Key { unsigned char c; bool sh; };
static std::map<char, Key> keys;
static void mk() {
    const char *l = "abcdefghijklmnopqrstuvwxyz0123456789 ,./-;";
    const unsigned char s[] = {0x1c,0x32,0x21,0x23,0x24,0x2b,0x34,0x33,0x43,0x3b,0x42,0x4b,0x3a,0x31,0x44,0x4d,0x15,0x2d,0x1b,0x2c,0x3c,0x2a,0x1d,0x22,0x35,0x1a,
        0x45,0x16,0x1e,0x26,0x25,0x2e,0x36,0x3d,0x3e,0x46,0x29,0x41,0x49,0x4a,0x4e,0x4c};
    for (int i = 0; l[i]; i++) keys[l[i]] = {s[i], false};
    keys['"'] = {0x1e, true}; keys['('] = {0x3e, true}; keys[')'] = {0x46, true};
    keys['+'] = {0x4c, true}; keys['='] = {0x4e, true}; keys[':'] = {0x52, false};
    keys['|'] = {0x5a, false}; keys['*'] = {0x52, true};
}
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Buf rom, tape, disk[2]; int frames = 60; std::set<int> shots;
    std::multimap<int, std::pair<unsigned char, bool>> ev;
    t = new Vtb_sys; mk(); const char *pre = "shot"; const char *rec = 0; Buf rb; int rl = 0; unsigned long long rt = 0; bool rm = false;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--rom") rom = load(argv[++i]);
        else if (a == "--tape") tape = load(argv[++i]);
        else if (a == "--disk") disk[0] = load(argv[++i]);
        else if (a == "--disk1") disk[1] = load(argv[++i]);
        else if (a == "--fm8") t->fm8 = 1;
        else if (a == "--set1") t->romset = 1;
        else if (a == "--turbo") t->tape_turbo = 1;
        else if (a == "--boot") t->bootrom_sel = atoi(argv[++i]);
        else if (a == "--frames") frames = atoi(argv[++i]);
        else if (a == "--record") rec = argv[++i];
        else if (a == "--out") pre = argv[++i];
        else if (a == "--shot") { char *p = strtok(argv[++i], ","); while (p) { shots.insert(atoi(p)); p = strtok(0, ","); } }
        else if (a == "--key") {
            char *p = argv[++i]; int f = strtol(p, &p, 10); p++;
            for (; *p; p++, f += 6) {
                Key k = keys[*p];
                if (k.sh) ev.insert({f, {0x12, true}});
                ev.insert({f + 1, {k.c, true}}); ev.insert({f + 3, {k.c, false}});
                if (k.sh) ev.insert({f + 4, {0x12, false}});
            }
        } else { fprintf(stderr, "what? %s\n", a.c_str()); return 1; }
    }
    t->reset = 1;
    for (int i = 0; i < 100; i++) tick();
    t->locked = 1;
    for (int i = 0; i < 12000; i++) tick();
    t->reset = 0;
    auto dl = [&](Buf &b, bool is_rom) {
        if (is_rom) t->rom_download = 1; else t->tape_download = 1;
        for (size_t i = 0; i < b.size(); i++) {
            t->ioctl_addr = i; t->ioctl_dout = b[i]; t->ioctl_wr = 1; tick(); t->ioctl_wr = 0;
            for (int k = 0; k < 15; k++) tick();
        }
        for (int k = 0; k < 200; k++) tick();
        t->rom_download = 0; t->tape_download = 0;
        for (int k = 0; k < 200; k++) tick();
    };
    dl(rom, true);
    if (!tape.empty()) dl(tape, false);
    for (int d = 0; d < 2; d++) if (!disk[d].empty()) {
        t->img_size = disk[d].size(); t->img_mounted = 1 << d; tick(); tick(); t->img_mounted = 0;
        for (int k = 0; k < 100; k++) tick();
    }
    t->reset = 1; for (int i = 0; i < 1000; i++) tick(); t->reset = 0;

    std::vector<unsigned char> fb(640 * 200 * 3); int x = 0, y = 0, fr = 0, ohb = 1, ovb = 1;
    int sdst = 0, sdd = 0, sdw = 0, sdcnt = 0, sdtm = 0; unsigned long lba = 0, nrd = 0, nwr = 0;
    while (fr <= frames) {
        tick();
        if (rec && t->tape_motor) {
            if (!rm) { rm = true; rt = clks; rl = t->tape_out; }
            else if (rl != t->tape_out || clks - rt > 30000ull * 432) {
                unsigned d = (clks - rt + 216) / 432; rb.push_back((rl ? 0x80 : 0) | (d >> 8)); rb.push_back(d & 255);
                rt = clks; rl = t->tape_out;
            }
        } else rm = false;
        // io controller, one block at a time
        if (sdst == 0) {
            int r = t->sd_rd | t->sd_wr;
            if (r) { sdd = (r & 1) ? 0 : 1; sdw = (t->sd_wr >> sdd) & 1; lba = sdd ? t->sd_lba1 : t->sd_lba0; sdtm = 9600; sdst = 1; sdcnt = 0; }
        } else if (sdst == 1) { if (--sdtm == 0) { t->sd_ack = 1 << sdd; t->sd_buff_addr = 0; sdtm = 40; sdst = 2; (sdw ? nwr : nrd)++; } }
        else if (sdst == 2) {
            t->sd_buff_wr = 0;
            if (--sdtm == 1 && sdcnt < 512) {
                size_t o = lba * 512 + sdcnt;
                if (sdw) { if (o < disk[sdd].size()) disk[sdd][o] = sdd ? t->sd_buff_din1 : t->sd_buff_din0; }
                else { t->sd_buff_dout = o < disk[sdd].size() ? disk[sdd][o] : 0; t->sd_buff_wr = 1; }
            } else if (sdtm == 0) {
                if (++sdcnt >= 512) { if (sdcnt > 513) { t->sd_ack = 0; sdst = 3; sdtm = 100; } else sdtm = 20; }
                else { t->sd_buff_addr = sdcnt; sdtm = 16; }
            }
        } else if (--sdtm == 0) sdst = 0;

        if (t->ce_pix) {
            int hb = t->hblank, vb = t->vblank;
            if (!hb && !vb && x < 640 && y < 200) {
                unsigned char *p = &fb[(y * 640 + x) * 3]; int g = t->grb;
                p[0] = g & 2 ? 255 : 0; p[1] = g & 4 ? 255 : 0; p[2] = g & 1 ? 255 : 0; x++;
            }
            if (hb && !ohb) { if (x) y++; x = 0; }
            if (vb && !ovb) {
                if (shots.count(fr)) {
                    char n[200]; snprintf(n, 200, "%s_%05d.ppm", pre, fr); FILE *f = fopen(n, "wb");
                    fprintf(f, "P6\n640 200\n255\n"); fwrite(fb.data(), 1, fb.size(), f); fclose(f);
                    printf("frame %d: held %u late %u sd r%lu w%lu tape %d\n", fr, t->held_main, t->late_fetch, nrd, nwr, t->tape_playing); fflush(stdout);
                }
                fr++; y = 0; x = 0;
                for (auto r = ev.equal_range(fr); r.first != r.second; ++r.first) {
                    auto e = r.first->second;
                    t->ps2_key = ((t->ps2_key ^ 0x400) & 0x400) | (e.second ? 0x200 : 0) | e.first;
                    for (int k = 0; k < 2000; k++) tick();
                }
            }
            ohb = hb; ovb = vb;
        }
    }
    if (rec) {
        FILE *f = fopen(rec, "wb"); unsigned char h[18] = "XM7 TAPE IMAGE 0"; fwrite(h, 1, 18, f);
        fwrite(rb.data(), 1, rb.size(), f); fclose(f); printf("recorded %zu entries\n", rb.size() / 2);
    }
    printf("done %d frames, held %u, late %u, sd r%lu w%lu\n", fr, t->held_main, t->late_fetch, nrd, nwr);
    return 0;
}
