# tools/lint — Quartus-free lint + unit test

* `lint.sh` — verilator lint of the whole design. The VHDL cores (`T80s`,
  `t48_core`) and verilator-incompatible upstream files are stubbed
  (`lint_stub_*.sv`); everything else is the real RTL.
* `tb_track_buf.sv` — iverilog unit test for `rtl/track_buf.sv`: fills two
  tracks over a mock user_io `sd_*` stream and verifies every byte of every
  sector through the stream port (includes the `&sd_buff_addr` before the
  byte-511-strobe ordering that cost a byte).
* `tb_floppy_ctrl_write.sv` — the OUT 83 / OUT 80 write sequencer in
  `rtl/floppy_ctrl.sv` (32 us/byte pacing, data/offsets, commit rules).
* `tb_track_buf_write.sv` — dirty tracking and SD write-back in `rtl/track_buf.sv`
  over a mock user_io cmd 18h (see `doc/disk_protocol_findings.md` §24).
* `tb_aux_t0_latch.sv` — the 8035 T0 sector-pulse latch in `rtl/aux_8035.sv`:
  set by the hole edge, cleared by the P2.2 strobe, never re-asserted while
  the same hole is still present (see `doc/disk_protocol_findings.md` §23).

* `tb_floppy_ctrl_addr/buf_sync/sync_gate/field_phase.sv` — read path of
  `rtl/floppy_ctrl.sv`: address byte, sync gating on the track buffer, field phase.
* `tb_sd_mux.sv` — two drives' track buffers sharing the user_io block interface
  through `rtl/sd_mux.sv` (fills and write-backs reach the right slot and lba).
* `tb_aux_reset.sv` — 8035 reset polarity.

Run:

    tools/lint/lint.sh
    tools/lint/run_tests.sh
