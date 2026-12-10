#!/bin/sh
# The core with its RAM and cartridge in the SDRAM model against the same core on ideal
# memories: same frames and audio, no SDRAM protocol errors.
# Usage: sim/run.sh <work dir> <bios> <cart or -> <frames> [frame:joy ...]
# Needs ghdl (4.x) and verilator (5.x).
set -e
P=$(cd "$(dirname "$0")/.." && pwd)
U=$P/AtariLynx_MiSTer/rtl
mkdir -p "$1"
W=$(cd "$1" && pwd)
BIOS=$(realpath "$2")
CART=$3
[ "$CART" = - ] || CART=$(realpath "$CART")
N=$4
shift 4

cd "$W"
if [ ! -f lynxtop.v ] || [ "$P/lynxTop.vhd" -nt lynxtop.v ] || [ "$P/memorymux.vhd" -nt lynxtop.v ]; then
    # ghdl is stricter than Quartus about port ranges
    sed 's/savestate_number    => savestate_number,/savestate_number    => 0,/' "$P/lynxTop.vhd" > lynxTop_sim.vhd
    FILES=$(sed -n 's/.*VHDL_FILE \(AtariLynx_MiSTer.*\.vhd\).*/\1/p' "$P/files.qip" | grep -v '/dpram\|/fpsoverlay\|/export')
    GHDL="--std=08 -fsynopsys -frelaxed"
    ghdl -a $GHDL "$U/export.vhd" "$P/sim/dpram_sim.vhd" "$P/sim/fpsoverlay_sim.vhd" 2> ghdl.log
    (cd "$P" && ghdl -a $GHDL --workdir="$W" $FILES memorymux.vhd "$W/lynxTop_sim.vhd") 2>> ghdl.log
    ghdl --synth $GHDL --latches --out=verilog LynxTop > lynxtop.tmp 2>> ghdl.log
    mv lynxtop.tmp lynxtop.v
fi

for V in dut ref; do
    D=
    [ $V = ref ] && D=-DREF
    verilator --cc --exe --build -j 4 -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style $D \
        --top-module tb_lynx --Mdir "$W/$V" "$P/sim/tb_lynx.sv" "$P/sim/sdram_model.sv" \
        "$P/rtl/lynx_sdram.sv" lynxtop.v "$P/sim/tb_lynx.cpp" > "$V.build.log" 2>&1
    rm -f "$V"_*.ppm
done
./dut/Vtb_lynx "$BIOS" "$CART" "$N" dut_ "$@" > dut.txt &
PID=$!
./ref/Vtb_lynx "$BIOS" "$CART" "$N" ref_ "$@" > ref.txt
wait $PID
cmp dut.txt ref.txt && echo "frames and audio match the reference"
