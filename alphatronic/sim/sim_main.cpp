// usage: Vtb_sys mos.bin char.bin kbd.bin seconds out.ppm [keys] [disk1.img] [disk2.img]
// mos.bin and char.bin are the core's bundles (ALPHATRON.ROM / .R01); ROMSET=n selects the set.
// keys: PS/2 set 2 make codes in hex separated by spaces, typed from 9 s on (after the MOS RAM
// test); a code prefixed with + is held (shift) until the next key is released; wN waits N/10 s.
// Prints PC, R6 and a coarse screen (# = lit cell) every 0.5 s; writes the last frame as PPM.
#include "Vtb_sys.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cstring>

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sys *t = new Vtb_sys;
    const int NMOS = 18432, NCHR = 6144, NKBD = 1024;
    std::vector<unsigned char> mos(NMOS), chr(NCHR), kbd(NKBD);
    FILE *f = fopen(argv[1], "rb"); fread(mos.data(), 1, NMOS, f); fclose(f);
    f = fopen(argv[2], "rb"); fread(chr.data(), 1, NCHR, f); fclose(f);
    f = fopen(argv[3], "rb"); fread(kbd.data(), 1, NKBD, f); fclose(f);
    double secs = atof(argv[4]);
    // key events: {time in clk_sys cycles, code, pressed}
    struct ev { long long t; int code; int pressed; };
    std::vector<ev> evs;
    if (argc > 6) {
        long long tt = 9LL * 48000000;
        const long long hold = 48000000LL * 60 / 1000, gap = 48000000LL * 60 / 1000;
        char *p = argv[6];
        int held = -1;
        while (*p) {
            while (*p == ' ') p++;
            if (!*p) break;
            if (*p == 'w') { tt += (long long)(strtod(p + 1, &p) * 4800000); continue; }
            int mod = (*p == '+');
            if (mod) p++;
            int code = strtol(p, &p, 16);
            if (mod) { evs.push_back({tt, code, 1}); held = code; tt += gap; continue; }
            evs.push_back({tt, code, 1});
            tt += hold;
            evs.push_back({tt, code, 0});
            if (held >= 0) { evs.push_back({tt + gap / 2, held, 0}); held = -1; }
            tt += gap;
        }
    }
    size_t evi = 0;
    // floppy image in slot 0, served like user_io: latency, sd_ack, 512 strobed bytes
    std::vector<unsigned char> disks[2];
    for (int k = 0; k < 2; k++) {
        FILE *df = argc > 7 + k && argv[7 + k][0] ? fopen(argv[7 + k], "rb") : NULL;
        if (df) { fseek(df, 0, SEEK_END); disks[k].resize(ftell(df)); fseek(df, 0, SEEK_SET); fread(disks[k].data(), 1, disks[k].size(), df); fclose(df); }
    }
    int sd_state = 0, sd_k = 0, sd_drive = 0;
    long long sd_t = 0;
    unsigned sd_lba_l = 0;
    const long long PS_SYS = 20833, PS_VID = 39683;
    long long t_sys = 0, t_vid = 0, now = 0, end = (long long)(secs * 1e12);
    long long dl = 0, nsys = 0;
    std::vector<unsigned char> img(640 * 288);
    int x = 0, y = 0, capturing = 0, frames = 0, oldvb = 0, oldbeep = 0;
    t->reset = 1;
    t->rom_set = getenv("ROMSET") ? atoi(getenv("ROMSET")) : 0;   // 0 P2 German, 1 P2 Spanish, 2 P2U
    while (now < end) {
        if (t_sys <= t_vid) {
            now = t_sys;
            // drive inputs on the falling half: set before the rising edge
            if (dl < NMOS + NCHR + NKBD) {
                t->rom_wr = dl < NMOS;
                t->crom_wr = dl >= NMOS && dl < NMOS + NCHR;
                t->kbd_rom_wr = dl >= NMOS + NCHR;
                t->dl_addr = dl < NMOS ? dl : dl < NMOS + NCHR ? dl - NMOS : dl - NMOS - NCHR;
                t->dl_data = dl < NMOS ? mos[dl] : dl < NMOS + NCHR ? chr[dl - NMOS] : kbd[dl - NMOS - NCHR];
                dl++;
            } else {
                t->rom_wr = 0;
                t->crom_wr = 0;
                t->kbd_rom_wr = 0;
                if (dl++ > NMOS + NCHR + NKBD + 100) t->reset = 0;
            }
            // mount the image shortly after reset
            // mount the images shortly after reset, one at a time (img_size is shared)
            int mk = (nsys >= 20000 && nsys < 20010) ? 0 : (nsys >= 30000 && nsys < 30010) ? 1 : -1;
            t->img_mounted = (mk >= 0 && !disks[mk].empty()) ? 1 << mk : 0;
            if (mk >= 0) t->img_size = disks[mk].size();   // user_io holds it after the mount
            t->sd_buff_wr = 0;
            switch (sd_state) {
            case 0:
                if (t->sd_rd | t->sd_wr) {
                    sd_drive = (t->sd_rd | t->sd_wr) & 2 ? 1 : 0;
                    sd_lba_l = t->sd_lba;
                    sd_state = (t->sd_rd ? 1 : 3);
                    sd_t = nsys + 4800;   // 100 us
                }
                break;
            case 1:   // read: ack, then one byte every 8 clocks
                if (nsys >= sd_t) { t->sd_ack = 1; sd_k = 0; sd_state = 2; sd_t = nsys + 8; }
                break;
            case 2:
                if (nsys >= sd_t) {
                    if (sd_k < 512) {
                        size_t o = (size_t)sd_lba_l * 512 + sd_k;
                        t->sd_buff_addr = sd_k;
                        t->sd_buff_dout = (o < disks[sd_drive].size()) ? disks[sd_drive][o] : 0xE5;
                        t->sd_buff_wr = 1;
                        sd_k++;
                        sd_t = nsys + 8;
                    } else { t->sd_ack = 0; sd_state = 0; }
                }
                break;
            case 3:   // write: ack, read sd_buff_din one clock after each address
                if (nsys >= sd_t) { t->sd_ack = 1; sd_k = 0; t->sd_buff_addr = 0; sd_state = 4; sd_t = nsys + 4; }
                break;
            case 4:
                if (nsys >= sd_t) {
                    size_t o = (size_t)sd_lba_l * 512 + sd_k;
                    if (o < disks[sd_drive].size()) disks[sd_drive][o] = t->sd_buff_din;
                    if (++sd_k < 512) { t->sd_buff_addr = sd_k; sd_t = nsys + 4; }
                    else { t->sd_ack = 0; sd_state = 0; printf("sd write drive %d lba %u\n", sd_drive + 1, sd_lba_l); }
                }
                break;
            }
            t->key_strobe = 0;
            if (evi < evs.size() && nsys >= evs[evi].t) {
                t->key_strobe = 1;
                t->key_code = evs[evi].code & 0xFF;
                t->key_extended = (evs[evi].code >> 8) == 0xE0;
                t->key_pressed = evs[evi].pressed;
                evi++;
            }
            t->clk_sys = 1; t->eval(); t->clk_sys = 0; t->eval();
            t_sys += PS_SYS;
            nsys++;
            oldbeep = t->beep;
            if (nsys % 24000000 == 0 && nsys) {
                printf("t=%.1fs pc=%04x r6=%d\n", nsys / 48e6, t->pc, t->r6);
                for (int r = 0; r < 24; r++) {
                    char line[81];
                    for (int c = 0; c < 80; c++) {
                        int lit = 0;
                        for (int yy = 0; yy < 12; yy++) for (int xx = 0; xx < 8; xx++) lit |= img[(r * 12 + yy) * 640 + c * 8 + xx];
                        line[c] = lit ? '#' : '.';
                    }
                    line[80] = 0;
                    if (strchr(line, '#')) printf("%2d %s\n", r, line);
                }
                fflush(stdout);
            }
        } else {
            now = t_vid;
            t->clk_vid = 1; t->eval();
            // after the edge: registered outputs belong to the new hc
            if (t->ce_out == 0) { // ce was 1 at this edge (toggles)
                if (oldvb && !t->vblank) { frames++; capturing = 1; y = 0; x = 0; }
                if (capturing && !t->hblank && !t->vblank && y < 288) {
                    img[y * 640 + x] = t->pix;
                    if (++x == 640) { x = 0; y++; }
                }
                oldvb = t->vblank;
            }
            t->clk_vid = 0; t->eval();
            t_vid += PS_VID;
        }
    }
    f = fopen(argv[5], "wb");
    fprintf(f, "P5 640 576 255\n");
    for (int yy = 0; yy < 576; yy++)
        for (int xx = 0; xx < 640; xx++) fputc(img[(yy / 2) * 640 + xx] ? 255 : 0, f);
    fclose(f);
    printf("frames %d\n", frames);
    delete t;
    return 0;
}
