#!/bin/bash
# sdram_rotate against an ideal memory, both ways, and the sprite reads with their real timing.
# In the run with break 1 the differences are expected. "run.sh full": whole pictures (minutes)
cd "$(dirname "$0")"
S=../../common/mist-modules/scandoubler
OUT=$(mktemp -d)
one() {
    n=$1; shift
    iverilog -g2012 -s tb -o "$OUT/$n" "${@/#/-Ptb.}" tb.sv sdram_model.sv scaledepth.v ../sdram_rotate.sv \
        $S/{scandoubler,scandoubler_rotate,scandoubler_framing,scandoubler_linedouble,scandoubler_rgb_interp}.v \
        $S/{frac_interp,pixel_interp,unsigned_division}.v && vvp -n "$OUT/$n" | grep -v finish
}
H=32
[ "$1" = full ] && H=240
one r1 H=$H ROT=1 FILT=0 &
one r2 H=$H ROT=2 FILT=1 &
[ "$1" = full ] || one br H=$H ROT=2 FILT=0 BREAK=1 &
wait
rm -r "$OUT"
