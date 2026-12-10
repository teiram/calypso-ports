// tb_lynx <bios> <cart or -> <frames> <output prefix> [frame:joy ...]
// Downloads the files at the io controller's rate, prints a hash per frame and writes the
// frames that differ from the previous one as PPM. joy in hex, bits as the MiST joystick.
#include "Vtb_lynx.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>

static std::vector<uint8_t> load(const char *name) {
    std::vector<uint8_t> d;
    FILE *f = fopen(name, "rb");
    if (!f) { perror(name); exit(1); }
    int c;
    while ((c = fgetc(f)) != EOF) d.push_back(c);
    if (d.size() & 1) d.push_back(0);
    fclose(f);
    return d;
}

static Vtb_lynx *t;
static uint64_t clocks = 0;

static void tick() {
    t->clk = 1;
    t->eval();
    t->clk = 0;
    t->eval();
    clocks++;
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    auto bios = load(argv[1]);
    std::vector<uint8_t> cart;
    if (std::string(argv[2]) != "-") cart = load(argv[2]);
    int frames = atoi(argv[3]);
    std::map<int, int> joy;
    for (int i = 5; i < argc; i++) {
        int f, j;
        if (sscanf(argv[i], "%d:%x", &f, &j) == 2) joy[f] = j;
    }

    t = new Vtb_lynx;
    t->clk = 0;
    t->reset_in = 1;
    t->init = 1;
    for (int i = 0; i < 100; i++) tick();
    t->init = 0;
    for (int i = 0; i < 20000; i++) tick();

    for (size_t i = 0; i < bios.size() && i < 512; i++) {
        t->bios_wr = 1;
        t->bios_addr = i;
        t->bios_data = bios[i];
        tick();
    }
    t->bios_wr = 0;
    for (size_t i = 0; i < cart.size(); i += 2) {
        t->cart_wr = 1;
        t->cart_addr = i;
        t->cart_size = i;
        t->cart_data = cart[i] | cart[i + 1] << 8;
        tick();
        t->cart_wr = 0;
        for (int k = 0; k < 40; k++) tick();
    }
    t->reset_in = 0;

    std::vector<uint16_t> fb(16320, 0);
    uint64_t last_hash = 0, start = clocks;
    uint64_t ahash = 1469598103934665603ull;
    uint16_t last_audio = 0;
    int frame = 0;
    while (frame < frames && clocks - start < (uint64_t)frames * 2500000) {
        tick();
        if ((uint16_t)t->audio_l != last_audio) {
            last_audio = t->audio_l;
            ahash = (ahash ^ last_audio) * 1099511628211ull;
        }
        if (!t->pixel_we) continue;
        fb[t->pixel_addr] = t->pixel_data;
        if (t->pixel_addr != 16319) continue;
        uint64_t h = 1469598103934665603ull;
        for (auto p : fb) h = (h ^ p) * 1099511628211ull;
        printf("%d %016llx %016llx\n", frame, (unsigned long long)h, (unsigned long long)ahash);
        if (h != last_hash) {
            char name[512];
            snprintf(name, sizeof name, "%s%04d.ppm", argv[4], frame);
            FILE *f = fopen(name, "wb");
            fprintf(f, "P6\n160 102\n255\n");
            for (auto p : fb) {
                fputc((p >> 8 & 15) * 17, f);
                fputc((p >> 4 & 15) * 17, f);
                fputc((p & 15) * 17, f);
            }
            fclose(f);
        }
        last_hash = h;
        frame++;
        if (joy.count(frame)) t->joy = joy[frame];
        fflush(stdout);
    }
    fprintf(stderr, "%d frames, %llu clocks, errors %d, refreshes %d, stalled slots %d\n", frame,
        (unsigned long long)(clocks - start), t->errors, t->refreshes, t->stalls);
    return t->errors != 0;
}
