#!/bin/sh
# Whole-system test under Verilator: ./sys.sh <COCO3.ROM> [seconds] [keys]
# COCO3.ROM comes from tools/mkrom.py. keys: PS/2 make codes typed from KEYT s on, see
# sim_main.cpp. TURBO, MPI and TRACE are passed to the simulation; VFLAGS to Verilator.
# Writes the last frame to $WORK/screen.ppm.
set -e
here=$(cd "$(dirname "$0")" && pwd)
work=${WORK:-${TMPDIR:-/tmp}/coco3-sys}
rom=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
secs=${2:-2}
keys=$3
up=$here/../CoCo3_MiSTer/rtl
rtl=$here/../rtl
mkdir -p "$work"
cd "$work"
opts="--std=08 -fsynopsys -frelaxed"
ghdl -a $opts $up/rom/coco3_char_rom.vhd $up/rom/coco_rom_16.vhd $rtl/coco_vid_ram_buf.vhd
for e in coco3_char_rom coco_rom_16 coco_vid_ram_buf; do
    ghdl --synth $opts --out=verilog $e > $e.v 2> /dev/null
done
# VDAC palette RAM contents
python3 - "$up/VDAC.mif" <<'PY'
import re, sys
mem = [0] * 256
for m in re.finditer(r'^\s*([0-9A-Fa-f]+)\s*:\s*([0-9A-Fa-f]+);', open(sys.argv[1]).read(), re.M):
    mem[int(m.group(1), 16)] = int(m.group(2), 16)
open('VDAC.hex', 'w').write('\n'.join('%04x' % v for v in mem) + '\n')
PY
# Verilator does not take initialised wire arrays: declare, then assign
sed -E 's/^(\s*wire\s+\[7:0\]\s+)(\w+)(\[0:[0-9]+\])\s*=\s*(.*);/\1\2\3; assign \2 = \4;/' $up/Auto_Run.sv > Auto_Run.sv
# wd1793: regs declared inside generate blocks but used outside (Verilator)
python3 - "$up/wd1793.sv" <<'PY'
import sys
s = open(sys.argv[1]).read()
for decl in ('\t\treg buff_wr;\n', '\t\treg  [7:0] spt_addr;\n'):
    assert s.count(decl) == 1, decl
    s = s.replace(decl, '')
s = s.replace('module wd1793', 'module wd1793', 1)
i = s.index(');', s.index('module wd1793')) + 2
s = s[:i] + '\nreg buff_wr;\nreg [7:0] spt_addr;\n' + s[i:]
open('wd1793.sv', 'w').write(s)
PY
verilator --cc --exe --build -O2 -j 8 -Wno-fatal -Wno-lint -Wno-style -Wno-PROCASSWIRE -Wno-BLKANDNBLK $VFLAGS --top-module tb_sys \
    -I$up -I$rtl \
    $here/tb_sys.sv $here/sim_models.sv coco3_char_rom.v coco_rom_16.v coco_vid_ram_buf.v \
    $up/PS2_Key/ps2_keyboard.v $up/Mister_Video.v $rtl/cocokey.v \
    $up/UART_6551/uart_6551.v $up/UART_6551/6551tx.v $up/UART_6551/6551rx.v \
    $rtl/mc6809glb.v $up/cassette.v $up/rtc.sv $up/AMW.v $up/square_gen.v \
    $up/fdc.sv $up/sdc.sv $up/sdc_top.sv $work/Auto_Run.sv $up/ps2_mouse.v $work/wd1793.sv \
    $up/coco_mem_fetch.sv $up/EE_Cold_Bt.v $up/Cassette_Write.sv \
    $rtl/coco3fpga.sv $rtl/sdram.sv $rtl/sdram_aux.sv \
    $here/sim_main.cpp -o Vtb_sys > verilator.log
./obj_dir/Vtb_sys "$rom" "$secs" screen.ppm "$keys"
echo "last frame: $work/screen.ppm"
