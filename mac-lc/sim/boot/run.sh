#!/bin/bash
# Boots the real ROM on maclc_calypso.sv with Verilator. The PLLs, memories, user_io,
# data_io, i2s and mist_video are models (stubs.sv). Writes a frame per second as .ppm.
#   run.sh <work folder> <milliseconds of machine time> [+mem=n] [+rst=ms +mem2=n] [+flop=ms]
#   (about 75 s per second)
# mem: value of the Memory option (0 to 2); rst: reset at that time, with mem2;
# flop: mount floppy.img at that time instead of at the start.
# The work folder needs boot0.rom, and optionally disk.img, pram.img and floppy.img,
# which are written to: use copies.
set -e
P=$(cd "$(dirname "$0")/../.." && pwd)
U=$P/MacLC_MiSTer/rtl
cd "$1"
mkdir -p src
ln -sfn "$P/MacLC_MiSTer" MacLC_MiSTer
# scsi.v swaps the sector bytes when it sees Verilator
sed 's/ifdef VERILATOR/ifdef NEVER/' $U/scsi.v > src/scsi.v
printf '`define BUILD_VERSION "sim"\n`define BUILD_DATE "0"\n' > build_id.v
verilator --cc --exe --build -j 0 -O3 --x-assign fast --x-initial fast --noassert \
    -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK --timescale-override 1ps/1ps \
    -CFLAGS "-O3 -march=native" --top-module tb -I. -I$U \
    +define+I2S_AUDIO=1 +define+NO_DIRECT_UPLOAD=1 +define+BIG_OSD=1 +define+USE_AUDIO_IN=1 \
    +define+CALYPSO=1 +define+USE_ASC_AUDIO=1 \
    $U/tg68k/{TG68K_Pack.sv,TG68K_ALU.v,TG68KdotC_Kernel.v,tg68k.v} src/scsi.v \
    $U/{cd_audio.sv,ps2_kbd.sv,ps2_mouse.v,adb.sv,adb_device.sv,via6522.sv,addrDecoder.v} \
    $U/{ariel_ramdac.sv,pseudovia.sv,asc.sv,v8_clocks.sv} \
    $U/egret/{m68hc05_alu.sv,m68hc05_core.sv} \
    $P/dataController_top.sv $P/{swim,floppy}.v $P/floppy_track_encoder.v $U/{mfm_track_encoder,scc}.v $U/uart/{rxuart,txuart}.v \
    $P/addrController_top.v $P/{ncr5380,egret_wrapper,maclc_v8_video,maclc_calypso}.sv \
    $P/rtl/{vram_psram,pram_save,floppy_sd}.sv "$P/sim/boot/stubs.sv" "$P/sim/boot/main.cpp" > build.log 2>&1
./obj_dir/Vtb "${@:2}"
