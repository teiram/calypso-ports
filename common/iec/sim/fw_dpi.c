// The disk drive of the firmware for tb_iec.sv. disk.d64 is the image and
// test.prg the file TEST in it.
#include <stdio.h>
#include <string.h>
#ifdef __cplusplus               // Verilator builds the C files as C++
extern "C" {
#endif
#include "cbmdos.h"

static FILE *image, *file;
static int out[65536], wr, rd;

static bool image_read(uint8_t drive, uint32_t offset, uint8_t *buffer, uint16_t len) {
  return drive == 0 && !fseek(image, offset, SEEK_SET) && fread(buffer, 1, len, image) == len;
}

static bool image_write(uint8_t drive, uint32_t offset, const uint8_t *buffer, uint16_t len) {
  return drive == 0 && !fseek(image, offset, SEEK_SET) && fwrite(buffer, 1, len, image) == len && !fflush(image);
}

static void core_send(const uint8_t *data, uint16_t len) {
  for (int i = 0; i < len; i++) out[wr++ & 0xffff] = data[i] | (i ? 0 : 256);
}

static const cbmdos_io_t io = {image_read, image_write, core_send};

void fw_init(void) {
  image = fopen("disk.d64", "r+b");
  file = fopen("test.prg", "rb");
  cbmdos_init(&io);
  fseek(image, 0, SEEK_END);
  cbmdos_mount(0, ftell(image), true);
}
void fw_message(int t, int v) { cbmdos_message(t, v); }
void fw_poll(void) { cbmdos_poll(); }
int fw_next(void) { return rd == wr ? -1 : out[rd++ & 0xffff]; }
static int byte_at(FILE *f, int i) {
  if (i < 0) { fseek(f, 0, SEEK_END); return ftell(f); }
  fseek(f, i, SEEK_SET);
  return fgetc(f);
}
int fw_file(int i) { return byte_at(file, i); }
int fw_image(int i) { return byte_at(image, i); }
#ifdef __cplusplus
}
#endif
