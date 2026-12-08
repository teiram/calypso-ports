#!/bin/sh
# GHDL test of the 8085 (T8085se + the T80 copy).
#   ./run.sh unit          RIM/SIM/interrupt checks, expected output in the comments of mkhex.py
#   ./run.sh mos <romdir>  MOS ROM set #1 booting to its prompt (about 8 minutes); pass more
#                          generics after the ROM folder, e.g. -gTRACE=true
set -e
here=$(cd "$(dirname "$0")" && pwd)
work=${WORK:-${TMPDIR:-/tmp}/alphatronic-sim}
mkdir -p "$work"
cd "$work"
opts="--std=08 -fsynopsys -frelaxed"
t80=$here/../../common/T80
rtl=$here/../rtl
ghdl -a $opts $t80/T80_Pack.vhd $t80/T80_ALU.vhd $t80/T80_Reg.vhd $t80/T80_MCode.vhd \
    $rtl/T80.vhd $rtl/T8085se.vhd $here/tb_8085.vhd
if [ "$1" = mos ]; then
    rom=$2
    shift 2
    python3 "$here/mkhex.py" "$work" "$rom"
    ghdl -r $opts tb_8085 -gROMFILE=mos.hex -gMOS=true -gCYCLES=24000000 "$@" 2>&1 | grep -v "warning\|^ *u0\|^ *\^"
else
    python3 "$here/mkhex.py" "$work"
    ghdl -r $opts tb_8085 -gROMFILE=unit.hex -gCYCLES=100000 2>&1 | grep -v "warning\|^ *u0\|^ *\^"
fi
