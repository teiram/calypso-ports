#!/bin/bash
# Runs tb_iec.sv: ./run.sh <C128.ROM> <mist-firmware folder> [verilator options]
#   e.g. ./run.sh C128.ROM ~/mist-firmware -GPOLL_US=500 -GBOUNCE=1
# Needs verilator, ghdl, cc65 and c1541 (VICE). Everything is built in ./build
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
ROM=$(realpath "$1"); FW=$(realpath "$2"); shift 2
T65=$SIM/../../../c128/C128_MiSTer/rtl/t65
BUILD=${BUILD:-$SIM/build}
mkdir -p "$BUILD"; cd "$BUILD"

# The C64 KERNAL, the test program and a disk with the file TEST
dd if="$ROM" bs=8192 skip=1 count=1 2>/dev/null | xxd -p -c1 > kernal.hex
ca65 "$SIM/prog.s" -o prog.o
echo 'MEMORY { M: start=$C000, size=$1000; } SEGMENTS { CODE: load=M, type=ro; }' > prog.cfg
ld65 -C prog.cfg prog.o -o prog.bin
xxd -p -c1 prog.bin > prog.hex
python3 -c "
import random
random.seed(1)
open('test.prg', 'wb').write(bytes([0, 0x30]) + bytes(random.randrange(256) for i in range(3000)))"
c1541 -format "test disk,01" d64 disk.d64 -attach disk.d64 -write test.prg test > /dev/null

# The 6502 in Verilog. The ALU has a signal with the name of its output
for f in T65_Pack T65_ALU T65_MCode T65; do
    sed -E 's/^( *)alu( *: )/\1alui\2/' "$T65/$f.vhd" > $f.vhd
    ghdl -a --std=08 -fsynopsys -frelaxed $f.vhd 2> /dev/null
done
ghdl --synth --std=08 -fsynopsys -frelaxed --out=verilog T65 2> /dev/null | sed 's/\bbreak\b/brk_f/g' > t65.v

gcc -c -O2 -I"$FW" "$FW/cbmdos.c" -o cbmdos.o
verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK "$@" \
    --top-module tb -CFLAGS "-I$FW" "$SIM/tb_iec.sv" "$SIM/../iec_device.sv" t65.v "$SIM/fw_dpi.c" \
    "$BUILD/cbmdos.o" > verilator.log 2>&1
./obj_dir/Vtb
echo 'The disk after SAVE:'
c1541 -attach disk.d64 -list -validate | grep -v '^attach'
