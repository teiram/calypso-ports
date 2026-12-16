#!/bin/bash
# Builds the simulation of the computer and the video output into the given folder.
#   sim/build.sh /tmp/gal && cd /tmp/gal && obj/Vtb 200 out 'print 1+1|'
# Frames, output prefix, keys to type from frame 40 (| = RETURN, < = backspace, ~ = 1 s wait), tape input level, tape file.
# Writes out.ppm, the last frame on the VGA pins, and out.snd, the tape output at 48 kHz (one signed byte each).
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"
T=../common/T80; V=../common/mist-modules; G=uGalaksija
for f in $T/T80_Pack.vhd $T/T80_ALU.vhd $T/T80_MCode.vhd $T/T80_Reg.vhd $T/T80.vhd $T/T80pa.vhd \
    $G/MMV.vhd $G/reset_gen.vhd $G/galaksija_keyboard_v2.vhd $G/Galaksija.vhd; do
    # names that VHDL-2008 or Verilog reserve
    sed -E 's/\bRELEASE\b/RELEASE_S/g; s/^(\s*)alu *: *T80_ALU/\1u_alu : T80_ALU/I' $f > "$OUT/$(basename $f)"
done
for n in rom:rom-8k charrom:CHARROM; do
    od -An -v -tx1 -w1 roms/${n#*:}.bin > "$OUT/${n%:*}.hex"
done
cp sim/*.v sim/main.cpp "$OUT"
# Verilator does not take the tri-state output
sed "s/1'bZ/1'b0/gi" $V/user_io.v > "$OUT/user_io.v"
M="$PWD/$V"; R="$PWD/rtl"
cd "$OUT"; rm -f *.cf
F="--std=08 -fsynopsys -fexplicit -frelaxed"
ghdl -a $F T80_Pack.vhd T80_ALU.vhd T80_MCode.vhd T80_Reg.vhd T80.vhd T80pa.vhd \
    MMV.vhd reset_gen.vhd galaksija_keyboard_v2.vhd Galaksija.vhd 2> analyse.log || { cat analyse.log; exit 1; }
ghdl --synth $F --latches --out=verilog galaksija 2> synth.log | sed -E 's/\\reg /regs_o /g; s/\bdo\b/do_o/g; s/\bbreak\b/break_o/g' > core.v
verilator --cc --exe --build -j 8 -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK \
    --top-module tb --Mdir obj -CFLAGS -O2 tb.v core.v models.v $R/video_frame.sv $R/tape_player.sv $M/mist_video.v user_io.v $M/osd.v $M/cofi.sv \
    $M/rgb2ypbpr.v $M/video_cleaner.v $(ls $M/scandoubler/*.v | grep -vE "sdram|scaledepth") main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
