#!/bin/sh
# Run every iverilog testbench in tools/lint. Each runs in a temporary directory,
# so VCD dumps do not land in the port.
#
# usage: tools/lint/run_tests.sh          (from the port root or anywhere)
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fails=0
run() {
    name="$1"
    shift
    if ! iverilog -g2012 -o "$TMP/$name.out" "$@" > "$TMP/$name.log" 2>&1; then
        echo "FAIL $name (compile)"
        cat "$TMP/$name.log"
        fails=$((fails + 1))
        return
    fi
    if (cd "$TMP" && vvp "$name.out" > "$name.run" 2>&1) && grep -q "TB PASS" "$TMP/$name.run"; then
        echo "PASS $name"
    else
        echo "FAIL $name"
        grep -E "FAIL|FATAL|TIMEOUT" "$TMP/$name.run" | head -20
        fails=$((fails + 1))
    fi
}

cd "$ROOT"
for tb in tools/lint/tb_floppy_ctrl_*.sv; do
    run "$(basename "$tb" .sv)" rtl/floppy_ctrl.sv "$tb"
done
for tb in tools/lint/tb_track_buf*.sv; do
    run "$(basename "$tb" .sv)" rtl/track_buf.sv "$tb"
done
run tb_sd_mux rtl/track_buf.sv rtl/sd_mux.sv tools/lint/tb_sd_mux.sv
for tb in tools/lint/tb_aux_*.sv; do
    run "$(basename "$tb" .sv)" rtl/aux_8035.sv tools/lint/lint_stub_t48.sv "$tb"
done

[ "$fails" -eq 0 ] && echo "ALL TESTS PASS" || { echo "$fails testbench(es) failed"; exit 1; }
