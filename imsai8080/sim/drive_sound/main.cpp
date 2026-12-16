// Writes the sounds of the drives to a WAV file: demo.wav
#include "Vdrive_sound.h"
#include <cstdio>
#include <cstdlib>
#include <vector>

int main() {
    Vdrive_sound *t = new Vdrive_sound;
    std::vector<short> out;
    long n = 0;
    auto run = [&](double ms) {
        for (long i = 0; i < (long)(ms * 36000); i++, n++) {
            t->clk = 0; t->eval(); t->clk = 1; t->eval();
            if (n % 750 == 0) out.push_back((short)t->audio);
        }
    };
    // a command to the controller: the track changes at once
    auto access = [&](int track, double ms) { t->track_0 = track; t->busy = 1; run(1); t->busy = 0; run(ms); };
    t->reset = 1; t->enable = 1; t->motor = 1; t->ready = 1; t->busy = 0; t->track_0 = 0; t->track_1 = 0;
    run(1); t->reset = 0;
    run(1500);
    access(0, 900);                                     // head load
    for (int i = 1; i <= 4; i++) access(i, 250);        // steps
    run(300); access(14, 600); access(54, 800);         // seeks
    run(2600);                                          // unload
    // a program loading
    access(0, 700);
    for (int tr : {2, 3, 5, 5, 14, 15, 16, 2, 30, 31, 32, 33, 2, 8}) access(tr, 150 + rand() % 3 * 80);
    run(3500);
    FILE *f = fopen("demo.wav", "wb");
    unsigned len = out.size() * 2, v; unsigned short h;
    auto w4 = [&](unsigned x) { v = x; fwrite(&v, 4, 1, f); }; auto w2 = [&](unsigned x) { h = x; fwrite(&h, 2, 1, f); };
    fwrite("RIFF", 4, 1, f); w4(36 + len); fwrite("WAVEfmt ", 8, 1, f); w4(16); w2(1); w2(1); w4(48000); w4(96000); w2(2); w2(16);
    fwrite("data", 4, 1, f); w4(len); fwrite(out.data(), 2, out.size(), f); fclose(f);
}
