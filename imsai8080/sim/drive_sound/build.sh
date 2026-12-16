#!/bin/bash
# Simulates the sounds of the drives and leaves them in the given folder, in demo.wav
set -e
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
cd "$(dirname "$0")"; P="$PWD"; cd "$OUT"
verilator --cc --exe --build -O3 --no-timing -Wno-fatal -Wno-lint -Wno-style --Mdir obj -CFLAGS -O2 \
    --top-module drive_sound "$P/../../rtl/fdc/drive_sound.sv" "$P/main.cpp" > verilator.log 2>&1 || { cat verilator.log; exit 1; }
obj/Vdrive_sound
echo "$OUT/demo.wav"
