#!/bin/sh
# Whole-system test under Verilator: ./sys.sh <romdir> [seconds] [keys] [disk1.img] [disk2.img]
# romdir holds the core's ALPHATRON.ROM / .R01 / .R02 (tools/mkroms.py); ROMSET=1 runs the
# P2 Spanish set, ROMSET=2 the P2U one.
# keys: PS/2 make codes typed after boot, see sim_main.cpp
# The MOS banner appears after its RAM test, at about 8 s of machine time (about 3 minutes).
set -e
here=$(cd "$(dirname "$0")" && pwd)
work=${WORK:-${TMPDIR:-/tmp}/alphatronic-sys}
rom=$1
secs=${2:-10}
keys=$3
disk=$4
disk2=$5
mkdir -p "$work"
cd "$work"
opts="--std=08 -fsynopsys -frelaxed"
t80=$here/../../common/T80
rtl=$here/../rtl
ghdl -a $opts $t80/T80_Pack.vhd $t80/T80_ALU.vhd $t80/T80_Reg.vhd $t80/T80_MCode.vhd $rtl/T80.vhd $rtl/T8085se.vhd
for f in t48_pack-p alu_pack-p cond_branch_pack-p decoder_pack-p pmem_ctrl_pack-p dmem_ctrl_pack-p \
    t48_comp_pack-p t48_tb_pack-p t48_core_comp_pack-p bus_mux alu clock_ctrl db_bus int upi41_db_bus \
    cond_branch decoder dmem_ctrl p1 p2 pmem_ctrl psw timer t48_core upi41_core; do
    ghdl -a $opts $rtl/t48/$f.vhd
done
ghdl --synth $opts --out=verilog T8085se > t8085_raw.v 2> /dev/null
ghdl --synth $opts --out=verilog upi41_core > upi41_raw.v 2> /dev/null
# GHDL 4.1 netlist fixes: Verilog-2005 keywords ('do'), an escaped name glued into another,
# and the net of the ALU instance port q clashing with the T80 signal ALU_Q
python3 - <<'PY'
import re
def fix(s):
    return re.sub(r'(\w+)_\\(\w+) ', r'\1_\2_x', s)
s = fix(open('t8085_raw.v').read())
i = s.index('wire [7:0] alu_q;')
j = s.index('wire [7:0] alu_q;', i + 1)
s = s[:j] + 'wire [7:0] alu_q_i;' + s[j + len('wire [7:0] alu_q;'):]
s = s.replace('.q(alu_q)', '.q(alu_q_i)')
s = re.sub(r'(assign alu_n\d+ = )alu_q;', r'\1alu_q_i;', s)
open('t8085.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '`end_keywords\n')
s = fix(open('upi41_raw.v').read())
open('upi41.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '`end_keywords\n')
PY
verilator --cc --exe --build -O2 -j 8 -Wno-fatal -Wno-lint -Wno-style $VFLAGS --top-module tb_sys \
    $here/tb_sys.sv t8085.v upi41.v $rtl/kbd_matrix.sv $rtl/keyboard.sv $rtl/wd1793.sv $rtl/sd_mux.sv $rtl/floppy.sv $rtl/alphatronic_sys.sv $rtl/video_timing.sv $rtl/video_gen.sv \
    $here/sim_main.cpp -o Vtb_sys > verilator.log
./obj_dir/Vtb_sys "$rom/ALPHATRON.ROM" "$rom/ALPHATRON.R01" "$rom/ALPHATRON.R02" "$secs" screen.ppm "$keys" "$disk" "$disk2"
echo "last frame: $work/screen.ppm"
