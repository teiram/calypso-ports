#!/bin/sh
# Video path simulation: synthetic game -> loader -> SDRAM -> line fetch -> video, compared
# with mkgame.py's reference rendering.  Usage: sim/run.sh <work dir>
set -e
cd "$(dirname "$0")"
W=${1:-/tmp/gnw-sim}
mkdir -p "$W"
python3 -I mkgame.py "$W/game.bin" "$W/ref.ppm"
iverilog -g2012 -DGAME="\"$W/game.bin\"" -DBYTE_CLKS=8 -o "$W/tb" \
    tb_video.sv sdram_model.v ../rtl/gnw_sdram.sv ../rtl/gnw_loader.sv \
    ../rtl/gnw_line_fetch.sv ../rtl/gnw_video.sv
(cd "$W" && vvp -n tb)
cmp "$W/frame.ppm" "$W/ref.ppm" && echo "frame matches the reference"
