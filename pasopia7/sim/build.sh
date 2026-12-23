#!/bin/bash
# Builds the simulation into the given folder.
#   sim/build.sh /tmp/pasopia && /tmp/pasopia/obj/Vtb romfolder 6 out '0|0|~print 1+2|'
set -e
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"
U="$PWD/Pasopia7_MiSTer/rtl"; T="$U/T80_v350"; P="$PWD"
cd "$OUT"
# the converter gives the outputs of this instance the names of other signals
sed -E 's/^(\s*)alu(\s*:\s*)/\1alu_i\2/I' $T/T80.vhd > T80.vhd
ghdl --synth --std=08 -fsynopsys --out=verilog -gMode=0 -gT2Write=1 -gIOWait=1 $T/T80_MCode.vhd $T/T80_ALU.vhd $T/T80_Reg.vhd T80.vhd $T/T80s.vhd -e T80s 2> ghdl.log | sed -E 's/\\reg /regs_o /g; s/\bdo\b/do_o/g' > t80.v
# the CPU only gets the clocks it uses: faster
sed -i -E 's/^module T80s\b/module T80s_core/' t80.v
verilator --cc --exe --build -j 8 -O3 --threads ${THREADS:-1} -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" --x-assign fast --x-initial fast --no-timing --unroll-count 1024 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
    ${TURBO:+-GTURBO=$TURBO} --top-module tb --Mdir obj -CFLAGS "-O3 -march=native" -I$U $P/sim/tb.sv $P/rtl/*.sv $P/dpram.sv $P/p7_lcd.sv $P/p7_fdd.sv $P/pasopia7.sv \
    $U/mc6845v/mc6845.v $U/sn76496/sn76496.v $U/i8255_m0.sv $U/z80ctc.sv $U/z80pio.sv $U/p7_kbd.sv $U/upd765_lite.sv $P/paso_video.sv $U/p7_tape.sv \
    t80.v $P/sim/main.cpp > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log; exit 1; }
echo "$OUT/obj/Vtb"
