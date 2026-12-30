#!/bin/bash
# Checks rotate_psram against an ideal memory with the same picture on both, and that the PSRAM is
# quiet while the picture is on the screen: small pictures both ways, with and without filter, a
# broken word that has to be noticed, and no powerpack. "run.sh full": 256x224 pictures
cd "$(dirname "$0")"
C=../..
S=$C/mist-modules/scandoubler
OUT=$(mktemp -d)
one() {
    n=$1; shift
    iverilog -g2012 $DEFS -s tb -o "$OUT/$n" "${@/#/-Ptb.}" tb.sv scaledepth.v ../rotate_psram.sv \
        $C/psram/psram.sv $C/psram/sim/{psram_model,altddio_out}.v \
        $S/{scandoubler,scandoubler_rotate,scandoubler_framing,scandoubler_linedouble,scandoubler_rgb_interp}.v \
        $S/{frac_interp,pixel_interp,unsigned_division}.v && vvp -n "$OUT/$n" | grep -v finish
}
if [ "$1" = full ]; then
    one f1 W=256 ROT=1 FRAMES=4 WARM=1 START=${START:-100} &
    one f2 W=256 ROT=2 FILT=1 FRAMES=4 WARM=1 START=${START:-100} &
else
    SMALL="W=64 H=48 VT=66 FRAMES=4"
    one r1 $SMALL ROT=1 &
    one r2 $SMALL ROT=2 FILT=1 &
    one br $SMALL ROT=1 BREAK=1 &
    one off OFF=1 &
fi
wait
rm -r "$OUT"
