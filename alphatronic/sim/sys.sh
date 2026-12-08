#!/bin/sh
# Whole-system test under Verilator: ./sys.sh <romdir> [seconds]
# The MOS banner appears after its RAM test, at about 8 s of machine time (about 3 minutes).
set -e
here=$(cd "$(dirname "$0")" && pwd)
work=${WORK:-${TMPDIR:-/tmp}/alphatronic-sys}
rom=$1
secs=${2:-10}
mkdir -p "$work"
cd "$work"
opts="--std=08 -fsynopsys -frelaxed"
t80=$here/../../common/T80
rtl=$here/../rtl
ghdl -a $opts $t80/T80_Pack.vhd $t80/T80_ALU.vhd $t80/T80_Reg.vhd $t80/T80_MCode.vhd $rtl/T80.vhd $rtl/T8085se.vhd
ghdl --synth $opts --out=verilog T8085se > t8085_raw.v 2> /dev/null
# GHDL 4.1 netlist fixes: Verilog-2005 keywords ('do'), an escaped name glued into another,
# and the net of the ALU instance port q clashing with the T80 signal ALU_Q
python3 - <<'PY'
import re
s = open('t8085_raw.v').read()
s = s.replace('u0_\\reg ', 'u0_reg_x')
i = s.index('wire [7:0] alu_q;')
j = s.index('wire [7:0] alu_q;', i + 1)
s = s[:j] + 'wire [7:0] alu_q_i;' + s[j + len('wire [7:0] alu_q;'):]
s = s.replace('.q(alu_q)', '.q(alu_q_i)')
s = re.sub(r'(assign alu_n\d+ = )alu_q;', r'\1alu_q_i;', s)
open('t8085.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '`end_keywords\n')
PY
verilator --cc --exe --build -O2 -j 8 -Wno-fatal -Wno-lint -Wno-style --top-module tb_sys \
    $here/tb_sys.sv t8085.v $rtl/alphatronic_sys.sv $rtl/video_timing.sv $rtl/video_gen.sv \
    $here/sim_main.cpp -o Vtb_sys > verilator.log
cat "$rom/caap_06_00_17.bin" "$rom/caap_05_01_12.bin" "$rom/caap_04_01_03.bin" > mos.bin
./obj_dir/Vtb_sys mos.bin "$rom/cajp_01_01_28.bin" "$secs" screen.ppm
echo "last frame: $work/screen.ppm"
