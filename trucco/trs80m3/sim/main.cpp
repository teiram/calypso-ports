// Vtb seconds 'keys' disk0 [disk1 [disk2 [disk3]]]
// Keys from the 4th second: | = ENTER, ~ = 1 s wait, ^ = BREAK. The images are written only in memory,
// and left in diskN.out if they change. TRACE=1 lists the commands to the controller, TRACE=2 also the data.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

static const long MHZ = 20, SEC = MHZ * 1000000;

// The ROM has the symbols in the places of a PC keyboard
static int key_row(char c, int &col, bool &shift) {
    shift = false;
    if (c >= 'a' && c <= 'z') c -= 32;
    if (c >= 'A' && c <= 'Z') { col = (c - '@') % 8; return (c - '@') / 8; }
    if (c == '\'' || c == '"') { shift = c == '"'; col = 0; return 0; }
    const char *low = "0123456789-;,=./", *high = ")!@#$% &*(_:<+>?";
    for (int i = 0; i < 16; i++) {
        if (c == low[i]) { col = i % 8; return 4 + i / 8; }
        if (c == high[i] && c != ' ') { shift = true; col = i % 8; return 4 + i / 8; }
    }
    col = c == '|' ? 0 : c == '^' ? 2 : 7;
    return 6;
}

int main(int argc, char **argv) {
    double seconds = atof(argv[1]);
    std::string keys = argv[2];
    int trace = getenv("TRACE") ? atoi(getenv("TRACE")) : 0;
    bool old_drv = false, old_wait = true, old_drq = false;
    long latency = getenv("SD_US") ? atol(getenv("SD_US")) * MHZ : 1000 * MHZ;
    std::vector<std::vector<unsigned char>> img;
    std::vector<bool> dirty;
    for (int i = 3; i < argc; i++) {
        std::vector<unsigned char> v;
        if (FILE *f = fopen(argv[i], "rb")) { for (int c; (c = fgetc(f)) != EOF;) v.push_back(c); fclose(f); }
        img.push_back(v); dirty.push_back(false);
    }
    Vtb *t = new Vtb;
    std::vector<unsigned char> vram(1024, 32);
    t->por = t->reset = 1;
    t->kb_cols = 0;
    long sd_t = -1; int sd_drive = 0; bool sd_write = false; long lba = 0, blocks_rd = 0, blocks_wr = 0;
    size_t key = 0; long key_t = 4 * SEC; bool down = false, shift = false; int row = 0, col = 0;
    bool old_wr = false, old_rd = false; int st = 0, sta = 0; long polls = 0;
    for (long n = 0; n < seconds * SEC; n++) {
        if (n == 100) t->por = 0;
        for (size_t i = 0; i < img.size(); i++) {
            if (n == 1000 + (long)i * 1000) { t->img_mounted = 1 << i; t->img_size = img[i].size(); }
            if (n == 1010 + (long)i * 1000) t->img_mounted = 0;
        }
        if (n == SEC / 5) t->reset = 0;
        // SD blocks with the sequence of user_io
        t->sd_buff_wr = 0;
        if (sd_t < 0 && !t->sd_ack && (t->sd_rd || t->sd_wr)) {
            sd_write = t->sd_wr; int m = t->sd_rd | t->sd_wr;
            sd_drive = m & 1 ? 0 : m & 2 ? 1 : m & 4 ? 2 : 3;
            lba = t->sd_lba; sd_t = 0; (sd_write ? blocks_wr : blocks_rd)++;
            if (sd_drive >= (int)img.size() || lba * 512 >= (long)img[sd_drive].size()) printf("%.3f block %ld outside of image %d\n", n / (double)SEC, lba, sd_drive);
        } else if (sd_t >= 0) {
            sd_t++;
            long b = sd_t - latency;
            if (b == 0) { t->sd_ack = 1; t->sd_buff_addr = 0; }
            if (b >= 10 && b < 10 + 512 * 8) {
                int i = (b - 10) / 8, p = (b - 10) % 8; size_t a = lba * 512 + i;
                auto &v = img[sd_drive];
                if (!sd_write) {
                    if (p == 0) { t->sd_buff_wr = 1; t->sd_buff_dout = a < v.size() ? v[a] : 0; }
                    if (p == 1 && i < 511) t->sd_buff_addr = i + 1;
                } else {
                    if (p == 5 && a < v.size()) { if (v[a] != t->sd_buff_din) dirty[sd_drive] = true; v[a] = t->sd_buff_din; }
                    if (p == 6 && i < 511) t->sd_buff_addr = i + 1;
                }
            }
            if (b == 10 + 512 * 8 + 20) { t->sd_ack = 0; t->sd_buff_addr = 0; sd_t = -1; }
        }
        if (n >= key_t && key < keys.size()) {
            if (down) { down = false; key++; key_t = n + SEC / 12; }
            else if (keys[key] == '~') { key++; key_t = n + SEC; }
            else { row = key_row(keys[key], col, shift); down = true; key_t = n + SEC / 12; }
        }
        t->kb_cols = !down ? 0 : ((t->kb_rows >> row & 1) ? 1 << col : 0) | (shift && (t->kb_rows & 0x80) ? 1 : 0);
        t->clk = 1; t->eval(); t->clk = 0; t->eval();
        if (t->vram_we) vram[t->cpu_a & 1023] = t->cpu_do;
        if (trace) {
            if (t->fdc_wr && !old_wr && (t->cpu_a & 3) != 3) printf("%.5f w%d %02x\n", n / (double)SEC, t->cpu_a & 3, t->cpu_do);
            if (t->fdc_rd) { st = t->fdc_dout; sta = t->cpu_a & 3; }
            else if (old_rd && !sta && !(st & 1)) { static int last = -1; if (st != last) printf("%.5f status %02x\n", n / (double)SEC, st); last = st; }
        }
        if (trace > 1) {
            double ms = n * 1000.0 / SEC;
            if (t->fdc_wr && !old_wr && (t->cpu_a & 3) == 3) printf("%.4f data %02x\n", ms, t->cpu_do);
            if (t->drv_wr && !old_drv) printf("%.4f drive %02x\n", ms, t->cpu_do);
            if (t->wait_n != old_wait) printf("%.4f wait_n %d\n", ms, t->wait_n);
            if (t->drq != old_drq) printf("%.4f drq %d\n", ms, t->drq);
        }
        old_drv = t->drv_wr; old_wait = t->wait_n; old_drq = t->drq;
        old_wr = t->fdc_wr; old_rd = t->fdc_rd;
    }
    for (int y = 0; y < 16; y++) {
        std::string l;
        for (int x = 0; x < 64; x++) { int c = vram[y * 64 + x]; l += c >= 128 ? (c == 128 ? ' ' : '#') : c < 32 ? c + 64 : c; }
        printf("|%s|\n", l.c_str());
    }
    printf("blocks read %ld, written %ld, pc area %04x\n", blocks_rd, blocks_wr, t->cpu_a);
    for (size_t i = 0; i < img.size(); i++) if (dirty[i]) {
        std::string o = "disk" + std::to_string(i) + ".out"; FILE *f = fopen(o.c_str(), "wb"); fwrite(img[i].data(), 1, img[i].size(), f); fclose(f);
        printf("%s written\n", o.c_str());
    }
}
