// usage: Vtb_sys COCO3.ROM seconds out.ppm [keys]
// COCO3.ROM: 32K CoCo 3 ROM + 8K Disk BASIC (tools/mkrom.py), downloaded like data_io
// (index 0, reset held) after the PLL locks.
// keys: PS/2 set 2 make codes in hex separated by spaces, typed from KEYT seconds on
// (default 2.5); a code prefixed with + is held (shift) until the next key is released;
// wN waits N/10 s.
// Env: TURBO=n (turbo speed 0-6), MPI=n (Multi-Pak slot option 0-2), TRACE=1 prints CPU
// bus cycles, WTRACE=lo-hi (hex) prints CPU writes in that range, WAV=file writes the
// left channel (as the I2S output: unsigned made signed) at 48 kHz.
// Every 0.1 s prints the CPU address and bus cycle counts; writes the last frame as PPM.
#include "Vtb_sys.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sys *t = new Vtb_sys;
    if (argc < 4) { fprintf(stderr, "usage: Vtb_sys COCO3.ROM seconds out.ppm [keys]\n"); return 1; }
    std::vector<unsigned char> rom;
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 1; }
    int c;
    while ((c = fgetc(f)) != EOF) rom.push_back(c);
    fclose(f);
    double secs = atof(argv[2]);
    const char *out = argv[3];
    const bool trace = getenv("TRACE") != NULL;
    unsigned wlo = 1, whi = 0;
    if (getenv("WTRACE")) sscanf(getenv("WTRACE"), "%x-%x", &wlo, &whi);

    // clk_sys = 57.27 MHz: everything below counts clk_sys cycles
    const double FSYS = 57272727.0;
    // PS/2 keyboard: {time, byte}; the keyboard sends one frame per byte
    struct kb { long long t; int byte; };
    std::vector<kb> kbs;
    if (argc > 4) {
        double keyt = getenv("KEYT") ? atof(getenv("KEYT")) : 2.5;
        long long tt = (long long)(keyt * FSYS);
        const long long hold = (long long)(0.08 * FSYS), gap = (long long)(0.08 * FSYS);
        char *p = argv[4];
        int held = -1;
        auto send = [&](int code, int make) {
            if (code > 0xFF) { kbs.push_back({tt, code >> 8}); tt += (long long)(0.002 * FSYS); }
            if (!make) { kbs.push_back({tt, 0xF0}); tt += (long long)(0.002 * FSYS); }
            kbs.push_back({tt, code & 0xFF});
        };
        while (*p) {
            while (*p == ' ') p++;
            if (!*p) break;
            if (*p == 'w') { tt += (long long)(strtod(p + 1, &p) * 0.1 * FSYS); continue; }
            int mod = (*p == '+');
            if (mod) p++;
            int code = strtol(p, &p, 16);
            if (mod) { send(code, 1); held = code; tt += gap; continue; }
            send(code, 1);
            tt += hold;
            send(code, 0);
            if (held >= 0) { tt += gap / 2; send(held, 0); held = -1; }
            tt += gap;
        }
    }
    size_t kbi = 0;
    // PS/2 frame shifter: 11 bits, clock half period 40 us
    const long long PS2_HALF = (long long)(40e-6 * FSYS);
    int ps2_bits[11], ps2_n = -1, ps2_phase = 0;
    long long ps2_t = 0;
    t->ps2_clk = 1;
    t->ps2_data = 1;

    t->turbo_speed = getenv("TURBO") ? atoi(getenv("TURBO")) : 0;
    t->mpi_sel = getenv("MPI") ? atoi(getenv("MPI")) : 0;

    // clocks: CLK_114 edges every 4365 ps; CLK_57, CLK_28, CLK_14 divide it, all in phase
    // (one PLL VCO); SDRAM_CLK is CLK_114 2000 ps ahead (drawn as 6730 ps behind)
    const long long HALF = 4365, SDR_SHIFT = 2 * 4365 - 2000;
    long long t_main = HALF, t_sdr = HALF + SDR_SHIFT, end = (long long)(secs * 1e12);
    long long k = 0;          // CLK_114 half periods
    long long nsys = 0;       // clk_sys cycles
    t->CLK_114 = 0; t->CLK_57 = 0; t->CLK_28 = 0; t->CLK_14 = 0; t->SDRAM_CLK = 0;
    t->reset = 1;
    t->eval();

    // download: starts at 2000 clk_sys cycles, one byte every 20
    const long long DL_START = 2000, DL_EVERY = 20;
    long long dl_end = DL_START + (long long)rom.size() * DL_EVERY + 40;

    // video capture
    const int W = 1024, H = 320;
    std::vector<unsigned char> img(W * H * 3), last(W * H * 3);
    int x = 0, y = -1, width = 0, height = 0, frames = 0;
    int old_pix = 0, old_hb = 1, old_vb = 1;
    long long steps = 0, steps_rom = 0;
    long long next_report = (long long)(0.1 * FSYS);
    FILE *wav_f = getenv("WAV") ? fopen(getenv("WAV"), "wb") : NULL;
    unsigned wav_n = 0;
    double next_sample = 0;
    if (wav_f) fseek(wav_f, 44, SEEK_SET);

    while (t_main < end) {
        if (t_sdr < t_main) {
            t->SDRAM_CLK = !t->SDRAM_CLK;
            t->eval();
            t_sdr += HALF;
            continue;
        }
        k++;
        t->CLK_114 = k & 1;
        bool sys_rise = (k % 4) == 1;
        t->CLK_57 = ((k + 1) / 2) & 1;
        t->CLK_28 = ((k + 3) / 4) & 1;
        t->CLK_14 = ((k + 7) / 8) & 1;
        t->eval();
        t_main += HALF;
        if (!sys_rise) continue;
        nsys++;

        // after the clk_sys rising edge: registered outputs and new inputs
        if (nsys >= DL_START && nsys < dl_end) {
            long long i = (nsys - DL_START) / DL_EVERY, ph = (nsys - DL_START) % DL_EVERY;
            t->ioctl_download = 1;
            t->ioctl_index = 0;
            if (i < (long long)rom.size()) {
                t->ioctl_addr = i;
                t->ioctl_dout = rom[i];
                t->ioctl_wr = ph == 1;
            } else t->ioctl_wr = 0;
        } else {
            t->ioctl_download = 0;
            t->ioctl_wr = 0;
        }
        t->reset = nsys < dl_end + 100;

        // PS/2
        if (ps2_n < 0 && kbi < kbs.size() && nsys >= kbs[kbi].t) {
            int b = kbs[kbi++].byte, par = 1;
            ps2_bits[0] = 0;
            for (int i = 0; i < 8; i++) { ps2_bits[1 + i] = (b >> i) & 1; par ^= ps2_bits[1 + i]; }
            ps2_bits[9] = par;
            ps2_bits[10] = 1;
            ps2_n = 0; ps2_phase = 0; ps2_t = nsys;
        }
        if (ps2_n >= 0 && nsys >= ps2_t) {
            if (ps2_phase == 0) { t->ps2_data = ps2_bits[ps2_n]; t->ps2_clk = 1; ps2_phase = 1; ps2_t = nsys + PS2_HALF / 2; }
            else if (ps2_phase == 1) { t->ps2_clk = 0; ps2_phase = 2; ps2_t = nsys + PS2_HALF; }
            else { t->ps2_clk = 1; ps2_phase = 0; ps2_t = nsys + PS2_HALF / 2; if (++ps2_n == 11) { ps2_n = -1; t->ps2_data = 1; } }
        }
        t->eval();

        // CPU bus cycles
        if (t->dbg_step) {
            steps++;
            if (t->dbg_addr >= 0x8000) steps_rom++;
            if (trace) printf("%lld %04x %c %02x %06x %02x\n", nsys, t->dbg_addr, t->dbg_rw ? 'r' : 'w', t->dbg_data, t->dbg_sdaddr, t->dbg_rom);
            if (!t->dbg_rw && t->dbg_addr >= wlo && t->dbg_addr <= whi)
                printf("w %.4fs %04x=%02x %c\n", nsys / FSYS, t->dbg_addr, t->dbg_data,
                       (t->dbg_data & 0x3F) >= 0x20 ? (t->dbg_data & 0x3F) : (t->dbg_data & 0x3F) + 0x40);
        }

        // audio: 48 kHz samples of the left channel
        if (wav_f && nsys >= next_sample) {
            next_sample += FSYS / 48000.0;
            short v = (short)(t->audio ^ 0x8000);
            fwrite(&v, 2, 1, wav_f);
            wav_n++;
        }

        // video: sample on the rising edge of the pixel clock
        if (t->pix_clk && !old_pix) {
            if (old_vb && !t->vblank) {
                if (y > 0) { last = img; height = y; frames++; }
                y = 0;
                std::fill(img.begin(), img.end(), 0);
            }
            if (old_hb && !t->hblank) x = 0;
            if (!old_hb && t->hblank && !t->vblank && y >= 0) { if (x > width) width = x; y++; }
            if (!t->hblank && !t->vblank && y >= 0 && y < H && x < W) {
                unsigned char *px = &img[(y * W + x) * 3];
                px[0] = t->r; px[1] = t->g; px[2] = t->b;
                x++;
            }
            old_hb = t->hblank;
            old_vb = t->vblank;
        }
        old_pix = t->pix_clk;

        if (nsys >= next_report) {
            next_report += (long long)(0.1 * FSYS);
            printf("t=%.1fs addr=%04x steps=%lld rom=%lld frames=%d %dx%d\n",
                   nsys / FSYS, t->dbg_addr, steps, steps_rom, frames, width, height);
            fflush(stdout);
            if (frames && width && height) {
                FILE *o = fopen(out, "wb");
                fprintf(o, "P6 %d %d 255\n", width, height * 2);
                for (int yy = 0; yy < height * 2; yy++)
                    fwrite(&last[(yy / 2) * W * 3], 1, width * 3, o);
                fclose(o);
            }
        }
    }
    if (wav_f) {
        // RIFF header: 16 bit mono 48 kHz
        unsigned hdr[11] = {0x46464952, 36 + wav_n * 2, 0x45564157, 0x20746d66, 16, 0x00010001,
                            48000, 96000, 0x00100002, 0x61746164, wav_n * 2};
        fseek(wav_f, 0, SEEK_SET);
        fwrite(hdr, 4, 11, wav_f);
        fclose(wav_f);
    }
    delete t;
    return 0;
}
