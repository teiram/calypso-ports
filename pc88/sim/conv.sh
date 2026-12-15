S=$(cd "$(dirname "$0")" && pwd); F="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$S"; rm -rf $S/*.cf $S/src; mkdir $S/src; n=0
cd "${PORT:-$S/..}"
for f in addressmap_calypso_pkg.vhd $(cat $S/list | grep -v addressmap); do n=$((n+1)); sed -E 's/\bVMODE\b/V_MODE/gi' $f > $S/src/$(printf %03d $n)_$(basename $f); done
# the start-up wait of the SDRAM, 57 ms, is not worth simulating
sed -i -E 's/constant clockwtime.*:=50000;/constant clockwtime :integer :=20;/' $S/src/*sdramcde0cv*.vhd
python3 -I $S/fix.py $S; ghdl -a $F $S/src/001_*.vhd && ghdl -i $F $(ls $S/src/*.vhd | tail -n +2) && ghdl -m $F PC88MiSTer 2>&1 | grep -E "error" | head -20
ghdl --synth $F --latches --out=verilog -gSYSCLK=18750 -gUSE_OPN=3 -gRAMAWIDTH=22 -gRAMCAWIDTH=8 PC88MiSTer > $S/core.v 2> $S/synth.log; grep -v warning $S/synth.log | tail -8; wc -l $S/core.v
