#!/bin/sh
# Verilator lint of the Advantage port without Quartus.
#
# The VHDL cores (T80s, t48_core) and the verilator-incompatible upstream files
# (tristate SDRAM/SPI pins, reg-initializer quirks in osd.v/i2s.v, the indexed
# part-select in scandoubler_scaledepth.v) are replaced by interface stubs in
# this directory; everything else is the real RTL.
#
# usage: tools/lint/lint.sh          (run from the port root)
set -e
cd "$(dirname "$0")/../.."

verilator --lint-only --top-module advantage_calypso \
  +define+I2S_AUDIO=1 +define+NO_DIRECT_UPLOAD=1 +define+BIG_OSD=1 +define+USE_AUDIO_IN=1 -I. \
  advantage_calypso.sv rtl/advantage_sys.sv rtl/aux_8035.sv rtl/kbd_matrix.sv \
  rtl/floppy_ctrl.sv rtl/track_buf.sv rtl/sdram_adapter.sv rtl/video_gen.sv rtl/led_stretch.sv rtl/sd_mux.sv \
  tools/lint/lint_stub_pll.sv \
  tools/lint/lint_stub_t80s.sv tools/lint/lint_stub_t48.sv tools/lint/lint_stub_scaledepth.sv \
  tools/lint/lint_stub_user_io.sv tools/lint/lint_stub_data_io.sv tools/lint/lint_stub_sdram.sv \
  tools/lint/lint_stub_osd.sv tools/lint/lint_stub_i2s.sv \
  ../common/mist-modules/mist_video.v ../common/mist-modules/video_cleaner.v ../common/mist-modules/rgb2ypbpr.v \
  ../common/mist-modules/cofi.sv ../common/mist-modules/arcade_inputs.v \
  ../common/mist-modules/scandoubler/scandoubler.v ../common/mist-modules/scandoubler/scandoubler_rotate.v \
  ../common/mist-modules/scandoubler/scandoubler_linedouble.v ../common/mist-modules/scandoubler/scandoubler_framing.v \
  ../common/mist-modules/scandoubler/scandoubler_rgb_interp.v \
  ../common/mist-modules/scandoubler/pixel_interp.v ../common/mist-modules/scandoubler/frac_interp.v \
  ../common/mist-modules/scandoubler/unsigned_division.v \
  -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-DECLFILENAME \
  -Wno-PINCONNECTEMPTY -Wno-PINMISSING -Wno-TIMESCALEMOD \
  "$@"

verilator --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-DECLFILENAME \
  --top-module track_buf rtl/track_buf.sv

echo LINT OK
