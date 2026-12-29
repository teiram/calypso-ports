// Runs the machine in lockstep with the palo simulator and stops at the first
// microinstruction that differs. The disk comes from a model of the SD card, and
// the picture is taken from the video output.
//   cosim disk.dsk seconds outdir [-type "text" at_seconds]... [-mouse dx dy at]... [-disk1 disk.dsk] [-3k]
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>
#include "Valto_tb.h"
#include "Valto_tb___024root.h"
extern "C" {
#include "simulator/simulator.h"
extern uint16_t trace_bus, trace_alu;
}
#define S(n) (top->rootp->alto_tb__DOT__machine__DOT__alto_core__DOT__##n)
#define CHIP(n) (top->rootp->alto_tb__DOT__chip__DOT__##n)
static const int IMAGE[2] = {0x080000, 0x200000};

static const double HZ = 5.88e6;
static std::vector<uint8_t> card[2];
static uint8_t fb[808][608];
static struct simulator sim;

struct Event { double at; bool mouse; int a, b; bool done; };
struct Step { uint16_t mpc, bus, alu; int task; long long cyc; };

static alto_key key_of(char c, bool &shift) {
    static const std::map<char, alto_key> m = {
        {' ', AK_SPACE}, {'\n', AK_RETURN}, {'.', AK_PERIOD}, {',', AK_COMMA},
        {'/', AK_FSLASH}, {'-', AK_MINUS}, {'0', AK_0}, {'1', AK_1}, {'2', AK_2},
        {'3', AK_3}, {'4', AK_4}, {'5', AK_5}, {'6', AK_6}, {'7', AK_7}, {'8', AK_8}, {'9', AK_9}};
    shift = (c >= 'A' && c <= 'Z') || c == '?';
    if (c >= 'a' && c <= 'z') return (alto_key)(AK_A + c - 'a');
    if (c >= 'A' && c <= 'Z') return (alto_key)(AK_A + c - 'A');
    if (c == '?') return AK_FSLASH;
    if (c == '_') return AK_ARROW;
    auto i = m.find(c);
    return i == m.end() ? AK_NONE : i->second;
}

static void pgm(const std::string &name, bool ref) {
    FILE *f = fopen(name.c_str(), "wb");
    if (!f) return;
    fprintf(f, "P5 606 808 255\n");
    for (int y = 0; y < 808; y++)
        fwrite(ref ? &sim.displ.display_data[y * DISPLAY_STRIDE] : fb[y], 1, 606, f);
    fclose(f);
}

int main(int argc, char **argv) {
    if (argc < 4) return 2;
    double secs = atof(argv[2]);
    std::string out = argv[3];
    const char *file[2] = {argv[1], nullptr};
    bool ram3k = false;
    std::vector<Event> events;
    for (int i = 4; i < argc; i++) {
        if (!strcmp(argv[i], "-disk1") && i + 1 < argc) {
            file[1] = argv[++i];
        } else if (!strcmp(argv[i], "-3k")) {
            ram3k = true;
        } else if (!strcmp(argv[i], "-type") && i + 2 < argc) {
            double at = atof(argv[i + 2]);
            for (char *p = argv[i + 1]; *p; p++, at += 0.12) {
                events.push_back({at, false, *p, 1, false});
                events.push_back({at + 0.06, false, *p, 0, false});
            }
            i += 2;
        } else if (!strcmp(argv[i], "-mouse") && i + 3 < argc) {
            // A PS/2 packet moves 255 steps at most
            int dx = atoi(argv[i + 1]), dy = atoi(argv[i + 2]);
            for (double at = atof(argv[i + 3]); dx || dy; at += 0.01) {
                int x = std::clamp(dx, -255, 255), y = std::clamp(dy, -255, 255);
                events.push_back({at, true, x, y, false});
                dx -= x;
                dy -= y;
            }
            i += 3;
        }
    }

    simulator_initvar(&sim);
    if (!simulator_create(&sim, ram3k ? ALTO_II_3KRAM : ALTO_II_2KROM) || !disk_load_image(&sim.dsk, 0, file[0])) return 2;
    simulator_reset(&sim);
    const int disks = file[1] ? 2 : 1;
    std::vector<uint8_t> orig[2];
    for (int k = 0; k < disks; k++) {
        if (k && !disk_load_image(&sim.dsk, 1, file[1])) return 2;
        FILE *f = fopen(file[k], "rb");
        for (int c; (c = fgetc(f)) != EOF;) card[k].push_back(c);
        fclose(f);
        orig[k] = card[k];
    }

    VerilatedContext ctx;
    Valto_tb *top = new Valto_tb(&ctx);

    // The video clock is 23/20 of the system clock
    static uint8_t screen[1024][1280], shot[1024][1280];
    int vid_acc = 0, sx = 0, sy = 0, frames = 0;
    auto video = [&] {
        top->clk_vid = 0; top->eval();
        top->clk_vid = 1; top->eval();
        if (top->vblank) {
            if (sy) { memcpy(shot, screen, sizeof(shot)); frames++; }
            sy = sx = 0;
        } else if (top->hblank) {
            if (sx) sy++;
            sx = 0;
        } else if (sy < 1024 && sx < 1280) {
            screen[sy][sx++] = top->pixels & 2 ? 255 : 0;
            screen[sy][sx++] = top->pixels & 1 ? 255 : 0;
        }
    };

    // SD card: a byte every 24 clocks, faster than the SPI of the board
    int sd_state = 0, sd_wait = 0, sd_pos = 0, sd_disk = 0;
    uint32_t sd_block = 0;
    long long blocks_read = 0, blocks_written = 0;
    auto sd_card = [&] {
        top->sd_dout_strobe = 0;
        if (sd_wait) { sd_wait--; return; }
        switch (sd_state) {
        case 0:
            if (top->sd_rd || top->sd_wr) {
                sd_block = top->sd_lba;
                sd_disk = (top->sd_rd | top->sd_wr) >> 1;
                sd_state = top->sd_rd ? 1 : 3;
                top->sd_ack = 1; top->sd_buff_addr = 0; sd_pos = 0; sd_wait = 20;
            }
            break;
        case 1:
            top->sd_dout = sd_block * 512 + sd_pos < card[sd_disk].size() ? card[sd_disk][sd_block * 512 + sd_pos] : 0xA5;
            top->sd_dout_strobe = 1; sd_state = 2;
            break;
        case 2:
            if (sd_pos < 511) { top->sd_buff_addr = ++sd_pos; sd_state = 1; sd_wait = 22; }
            else { blocks_read++; sd_state = 5; sd_wait = 30; }
            break;
        case 3:
            sd_state = 4; sd_wait = 7;
            break;
        case 4:
            if (sd_block * 512 + sd_pos < card[sd_disk].size()) card[sd_disk][sd_block * 512 + sd_pos] = top->sd_din;
            if (sd_pos < 511) { top->sd_buff_addr = ++sd_pos; sd_state = 3; sd_wait = 14; }
            else { blocks_written++; sd_state = 5; sd_wait = 2000; }
            break;
        case 5: top->sd_ack = 0; sd_state = 0; sd_wait = 100; break;
        }
    };
    auto rise = [&] {
        top->clk = 1; top->eval();
        vid_acc += 23;
        while (vid_acc >= 20) { vid_acc -= 20; video(); }
        sd_card();
    };

    top->ram3k = ram3k;
    top->init = 1;
    for (int i = 0; i < 8; i++) { top->clk = 0; top->eval(); rise(); }
    top->init = 0;
    top->reset = 1;
    top->img_size = card[0].size();
    top->img_mounted = 1;
    long long load = 0;
    do {
        top->clk = 0; top->eval();
        rise();
        if (++load == 5) top->img_mounted = 0;
        if (load == 20 && disks == 2) top->img_mounted = 2;
        if (load == 25) top->img_mounted = 0;
        // The simulator starts with all the disks loaded
        if (load > 1000) top->reset = top->loading;
    } while (top->rootp->alto_tb__DOT__machine__DOT__core_reset || top->loading);
    int bad_load = 0;
    for (int k = 0; k < disks; k++) for (size_t i = 0; i < card[k].size() / 2; i++) {
        uint16_t c = card[k][2 * i] | card[k][2 * i + 1] << 8, r = CHIP(mem)[IMAGE[k] + i];
        if (r != c && bad_load++ < 10) printf("block %zu word %zu: %04x card %04x\n", i >> 8, i & 255, r, c);
    }
    printf("image loaded in %.2f s, wrong words %d\n", load / 47e6, bad_load);
    // The RAM of the simulator starts with zeros
    for (int i = 0; i < 1 << 18; i++) CHIP(mem)[i] = 0;

    long long cycles = secs * HZ, cyc = 0, n = 0, rom1 = 0, ram0 = 0;
    Step ring[24] = {};
    struct keyboard keyb;
    keyboard_reset(&keyb);
    bool failed = false;
    int line = 1, bad_lines = 0;
    memset(fb, 0, sizeof(fb));

    while (cyc < cycles && !failed) {
        if (cyc % 588 == 0) {
            for (auto &e : events) {
                if (e.done || e.at > cyc / HZ) continue;
                if (e.mouse) {
                    if (top->mouse_strobe) continue;
                    mouse_move(&sim.mous, e.a, e.b);
                    top->mouse_dx = e.a & 511;
                    top->mouse_dy = e.b & 511;
                    top->mouse_strobe = 1;
                } else {
                    bool shift;
                    alto_key k = key_of(e.a, shift);
                    if (e.b) keyboard_press_key(&keyb, k);
                    else keyboard_release_key(&keyb, k);
                    if (shift && e.b) keyboard_press_key(&keyb, AK_LSHIFT);
                    if (shift && !e.b) keyboard_release_key(&keyb, AK_LSHIFT);
                    simulator_update(&sim, &keyb, nullptr, nullptr);
                    uint64_t v = 0;
                    for (int i = 0; i < 4; i++) v |= (uint64_t)keyb.keys[i] << (16 * i);
                    top->keys = v;
                }
                e.done = true;
            }
        }
        for (int ph = 0; ph < 8 && !failed; ph++) {
            top->clk = 0; top->eval();
            bool wr = S(mem_wr);
            uint32_t a = S(mem_addr);
            uint16_t d = S(mem_din);
            // A line is complete when the next one starts
            if (S(fb_we) && S(fb_line) != line && S(fb_line) < 808) {
                if (memcmp(fb[line], &sim.displ.display_data[line * DISPLAY_STRIDE], 606)) {
                    if (bad_lines++ < 8) {
                        printf("line %d differs at %.4f s, words (core/ref):", line, cyc / HZ);
                        for (int w = 0; w < 38; w++) {
                            int c = 0, r = 0;
                            for (int i = 0; i < 16; i++) {
                                c = c << 1 | (fb[line][w * 16 + i] & 1);
                                r = r << 1 | (sim.displ.display_data[line * DISPLAY_STRIDE + w * 16 + i] & 1);
                            }
                            if (c != r) printf(" %d:%04x/%04x", w, c, r);
                        }
                        printf("\n");
                    }
                }
                line = S(fb_line);
            }
            if (S(fb_we) && S(fb_line) < 808 && S(fb_col) < 38)
                for (int i = 0; i < 16; i++)
                    fb[S(fb_line)][S(fb_col) * 16 + i] = (S(fb_data) >> (15 - i)) & 1 ? 255 : 0;
            if (S(exec)) {
                Step r = {S(alto_cpu__DOT__mpc), S(alto_cpu__DOT__bus_r), S(alto_cpu__DOT__alu_r), S(alto_cpu__DOT__ctask), cyc};
                // Number of the bank in the simulator
                static const int BANK[4] = {0, 2, 1, 3};
                if (ram3k) r.mpc = BANK[r.mpc >> 10] << 10 | (r.mpc & 1023);
                uint16_t ref_mpc = sim.mpc;
                int ref_task = sim.ctask;
                simulator_step(&sim);
                ring[n++ % 24] = r;
                rom1 += !ram3k && r.mpc >> 10 == 1;
                ram0 += ram3k ? r.mpc >> 10 != 0 : r.mpc >> 10 == 2;
                failed = r.mpc != ref_mpc || r.task != ref_task || r.bus != trace_bus || r.alu != trace_alu ||
                         sim.error || sim.cycle != ((cyc + 1) & 0x7FFFFFFF);
                if (wr && sim.mem[a] != d) {
                    printf("memory write %05x: %04x ref %04x\n", a, d, sim.mem[a]);
                    failed = true;
                }
                if (failed) {
                    for (long long i = std::max(0LL, n - 24); i < n; i++) {
                        Step &q = ring[i % 24];
                        printf("cyc %lld task %d mpc %d:%04o bus %04x alu %04x\n", q.cyc, q.task, q.mpc >> 10, q.mpc & 1023, q.bus, q.alu);
                    }
                    printf("ref cyc %d task %d mpc %d:%04o bus %04x alu %04x, mir %08x\n", sim.cycle - 1, ref_task,
                           ref_mpc >> 10, ref_mpc & 1023, trace_bus, trace_alu, S(alto_cpu__DOT__mir));
                }
            }
            rise();
            top->mouse_strobe = 0;
        }
        cyc++;
    }

    // Let the last changes go to the card, with the processor stopped: a reset
    // must not lose them
    top->reset = 1;
    for (int i = 0; i < 200; i++) { top->clk = 0; top->eval(); rise(); }
    int ram = 0;
    for (int i = 0; i < 1 << 18; i++) if ((i & 0xFFFF) < 0xFE00) ram += CHIP(mem)[i] != sim.mem[i];
    for (long long i = 0; i < 400000000 && (top->unsaved || i < 3000000); i++) { top->clk = 0; top->eval(); rise(); }

    // The records are in the opposite order in the image
    int written = 0, ram_words = 0, card_words = 0;
    for (int k = 0; k < disks; k++) for (size_t i = 0; i < card[k].size() / 2; i++) {
        struct disk_sector &q = sim.dsk.drives[k].sectors[i / 267];
        int w = i % 267;
        uint16_t c = card[k][2 * i] | card[k][2 * i + 1] << 8;
        written += c != (orig[k][2 * i] | orig[k][2 * i + 1] << 8);
        if (!w) continue;
        uint16_t ref = w < 3 ? q.header[3 - w] : w < 11 ? q.label[11 - w] : q.data[267 - w];
        ram_words += CHIP(mem)[IMAGE[k] + i] != ref;
        card_words += c != ref;
    }
    int px = 0, border = 0;
    for (int y = 0; y < 1024; y++)
        for (int x = 0; x < 1280; x++) {
            bool in = y >= 108 && y < 916 && x >= 336 && x < 942;
            if (in) px += shot[y][x] != fb[y - 108][x - 336];
            else border += shot[y][x] != 0;
        }
    printf("%s: %.3f s, %lld instructions, ROM1 %lld, RAM %lld, different lines %d\n",
           failed ? "FAILED" : "ok", cyc / HZ, n, rom1, ram0, bad_lines);
    printf("main memory words different %d, SDRAM errors %d\n", ram, CHIP(errors));
    printf("disk: %d words changed, %lld blocks saved, different in SDRAM %d, in the card %d\n", written, blocks_written, ram_words, card_words);
    printf("video: %d frames, pixels different %d, lit in the border %d\n", frames, px, border);
    failed |= bad_lines || CHIP(errors) || ram_words || card_words || bad_load || border || px || ram;
    pgm(out + "/core.pgm", false);
    pgm(out + "/ref.pgm", true);
    return failed;
}
