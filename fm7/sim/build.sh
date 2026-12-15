#!/bin/sh
# Builds the system simulation into the given folder (default: a temporary one).
#   sim/build.sh /tmp/fm7sim && cat FM-7_MiSTer/releases/boot1.rom FM-7_MiSTer/releases/boot.rom > /tmp/fm7.rom
#   /tmp/fm7sim/Vtb_sys --rom /tmp/fm7.rom --frames 300 --shot 300
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"
U=FM-7_MiSTer/rtl
FDC="FDC.v wd1793.sv"
[ -f FDC.v ] || FDC="$U/FDC.v $U/wd1793.sv"
verilator --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style \
    --top-module tb_sys --Mdir "$OUT" -CFLAGS -O2 \
    $U/clocks.svh sim/tb_sys.sv rtl/*.sv mc6809i.v mc6809s.v TIMER.v PERIPHERAL.v KEYBOARD.v \
    ROMLOAD.v t77_decode.v $FDC $U/wd1793_dpram.v $U/MDECODE.v $U/SDECODE.v $U/FLAGS.v $U/KANJI.v \
    $U/MFD.v $U/SRAM.v $U/ram.v $U/m139.v $U/x74138.v $U/x74139.v $U/JOYKEYS.v $U/AUDIOMIX.v \
    $U/SDRAM_MUX.v $U/jt12/jt49/jt49.v $U/jt12/jt49/jt49_cen.v $U/jt12/jt49/jt49_div.v \
    $U/jt12/jt49/jt49_eg.v $U/jt12/jt49/jt49_exp.v $U/jt12/jt49/jt49_noise.v "$PWD/sim/sim_main.cpp"
echo "$OUT/Vtb_sys"
