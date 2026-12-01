# Disk protocol findings (from boot-PROM + CP/M loader analysis, verified in tools/boot_sim)

Everything here was established by disassembling the boot EPROM (`roms/boot_eprom.bin`),
the CP/M cold-boot loader it loads into RAM (dumped live from the sim, disasm in
`/tmp/opencode/loader.asm`), and by running the full boot in the Python sim
(`tools/boot_sim/run_boot.py`). The RTL and the sim model must match these.

> Tool note (§23 onward): the co-simulation now lives in `tools/boot_sim/model.py`
> (one `Sys` mirroring the current RTL) with the runners `run_rtl.py` and
> `run_write.py`. `run_boot.py`, `rtl_model.py` and `dbuf_model.py`, mentioned in
> the older sections below, have been removed. `rtl/advantage_top.sv` is now
> `advantage_calypso.sv` in the port root.

## 1. Sector address byte — ROTATED track code (root cause of the loader hang)

The address byte is NOT `16*track + sector` (manual 3.12.2 item 4). The CP/M
loader's converter at `ED3C` (5-inch path at `ED7E`) computes:

    addr = ((cyl & 3) << 6) + (side << 4) + sec   (mod 256)

Disassembly of the exact path (disk track 0, sector 4, loaded at `ED3C`):

    ld a,l          ; l = 80h (+ bit 6 when set by the enclosing path)
    and 040h
    or b            ; b = cylinder
    rrca
    rrca
    and 0f0h        ; keeps ONLY (cyl&3)<<6 — the (cyl>>2)<<4 bits are discarded
    add a,d         ; d = sector
    ld d,a
    ld (fd78),a     ; expected code, compared at EE5B with the IN 80 value

For a long time this was wrongly documented as
`((cyl&3)<<6) + ((cyl>>2)<<4) + (side<<4) + sec`; that formula agrees only for
cyl 0..3, which is why the early boot analysis looked correct. From cyl 4 on it
is wrong (see §14).

Evidence from the loader's expectations (`FD78`, compared at `EE5B`):
`00h` for cyl0/sec0, `09h` for cyl0/sec9, `40h` for cyl1/sec0. Codes collide
already for cyl >= 4 (cyl4 -> 00h, same as cyl0); the real system relies on
step bookkeeping + the track-0 sensor, so this does not matter.

* RTL: `rtl/floppy_ctrl.sv` `trk_hi + trk_mid + rd_sec` sum.
* Sim: `tools/boot_sim/model.py` `Sys.addr_byte()` — updated to the same formula.
* Image LBA mapping is unaffected: `lba = (side*35 + trk)*10 + sec`.

## 2. Port 60h–6Fh parity status polarity: bit0 = 1 means NO error

Reading 6x returns FFh (all bits set = no parity error). (Refined in §25: bit 0
is a latched error, set by reading never-written RAM with checking enabled.) The PROM checks at
`88BC` and the CP/M BIOS at `FA55` (`IN A,(60); CPL; AND (HL); CALL NZ,fab7`
→ "RAM PARITY ERROR" panic) both treat bit0 = 0 as *error*. The old RTL
returned FEh, which flagged a permanent parity error.

## 3. Status1 (E0h) bit 3 is the raw sector/index hole pulse

Not `~nmi_active`. The PROM waits for it low before motor spin-up (`8024h`),
and the loader's mark-window reader (`EDE1`: `IN E0; AND 48h` = hole AND mark
both low) needs the real pulse to find the start of a slot. With the old
stuck-high bit3 the loader took the `EDF9` status2-nibble fallback path
(`EFA6`: `IN D0; AND 0Fh; CP 0Eh`) and behaved completely differently.

`HOLE_CLKS` is **2 ms** (`CLK_HZ/500`), matching the original `tools/aux_emu/run3b.py`
model. With a 5 ms T0 level the real 8035 firmware emits several extra P2.2 mark-high
pulses per hole (at +0.8/+1.7/+2.7/+3.7/+4.7 ms) instead of the expected pair. Changing
to 2 ms removes those extra pulses, but does **not** by itself remove the remaining `T4`
errors — see §14.

## 4. Boot PROM dispatch at 895Ah (jp 8bb6h) — NS-DOS boot block format

After drive spin-up the PROM jumps to `8BB6`: it prints "LOAD SYSTEM"
(string at `8141`), then reads trk0/sec4 and checks:

* byte0 must be in `D0h..F8h` (the NS-DOS load-address high byte, e.g. F8h
  = load at F800h) — checked at `8C41..8C47`;
* byte1 must be `76h` (NS-DOS signature) — checked at `8C50`.

On mismatch it sets an error bit (`OR 2` at `8C57`), retries the read every
~200 ms until a counter expires, then parks in a key-wait loop
(`CALL 8964` / `IN D0; AND 40h` ~2150/s; keypress -> `8C09` -> `JP 815E`).

**Neither provided image passes:**
* `CPMBASIC.NSI` trk0/sec4 = `C1 04 ...` (8080 loader code) — byte0 out of range;
* `DEMODIAG.NSI` trk0/sec4 = `F8 00 ...` — byte0 ok (load at F800h) but byte1
  is `00`, not `76`. No sector in either image has byte1 = 76h anywhere.

So with the unmodified PROM both disks reach the "LOAD SYSTEM" retry/
key-wait state (a live state, not a hang — the LED6 blink / LED7 burst
symptom matches the 200 ms retry reads).

**The real boot UX is the key-wait, not a patch (user-confirmed on the
genuine machine, whose PROM is the one we have):** at the "LOAD SYSTEM"
prompt, pressing **ENTER boots the disk — for both CPMBASIC.NSI and
DEMODIAG.NSI**. The path is: key reader `8A78` returns CR (0Dh) ->
`8C09: LD A,(2FD); LD B,A; XOR A; JP 815E` -> menu dispatcher `815E`
(re-prints "LOAD SYSTEM", re-reads key) -> CR dispatches to `81BB` ->
`INC A; JR 81CF` -> boot primitives (`8096` recalibrate etc.).

A runtime patch to the *sim only* emulates this: `patch_enter()` in
`run_boot.py` (`--enter`) redirects `895A: jp 8bb6h -> jp 8c09h` (the
key-received path) and `8A78 -> ld a,0dh; ret` (Enter pressed). This
boots CP/M fully in the sim (see section 8).

The earlier EPROM file patch (`0x95A -> jp 81bbh`) was WRONG and has been
reverted (`roms/boot_eprom.bin` == `roms/boot_eprom.orig.bin` again): on
hardware it entered `81BB` with the wrong A (3, from the 200 ms retry
path), producing C'=4 -> wrong drive in the `8096` recalibrate -> back to
the menu. In the real CR path the drive mask is *not* derived from `(2FD)`:
the dispatcher detects CR with `81A1: sub 0Dh; jr z, 81BB`, so A = 0 at
`81BB`, and `81BB: inc a` makes **A = 1** before `81CF: exx; ld c,a` —
**C' = 1 = drive 1**, matching what the sim used all along. Unrecognized
keys fall into the `81A6` re-prompt loop (print + `CALL 8A78` again),
which is why any non-dispatched key just re-prints "LOAD SYSTEM".

## 5. CP/M loader read protocol (RAM loader, EC00h-FFFFh)

Per sector read (`EE25`..`EE0E`), all through the loader's helpers:

* `OUT 82` sets rdflag; `OUT F8` toggles control bit3 (mark strobe);
* `EF04`: timeout-wait on a self-modifying `IN E0; AND nn` mask (the loader
  patches the mask per context — z80dasm shows `AND 00`);
* `IN 81` expect FBh sync (`EE4E`), then `IN 80` address byte (`EE59`),
  compared with expected code in `FD78` (`CP B` at `EE5B`);
* data loop `EE6E`: 2 bytes/iter, CRC `rol(crc ^ b)` in C, per-byte
  `CALL EEDE` = `IN E0; AND nn; RET Z` (mark-window gate);
* check byte at `EE81`, then `IN 82` (clears rdflag), `JP Z,EE00` advance:
  `(FD78)++`, count--, `CALL F03C` (just `BIT 3,(F3FF)` + EI), `IN 82`, RET.
* address mismatch -> `EE66` (err 59) / `EEA7` (err 3) -> `EE0E` -> retry.
* Seek `EFF9`/`F00D`: H steps, `OUT 81` x3 per step (dir+select, +0x10,
  -0x10), settle delays via `EF96`, checks E0 bit5 (track0) each step;
  loader direction bit5 = 1 = inward for positive delta (matches
  `STEP_INWARD_IS_1=1`).
* Loader state: `FD74` drive-ctrl base (bit4 step, bit5 dir, bit6 side,
  bits0-1 drive), `FD76/77/78` logical sector/unit/expected-address-code,
  `FD79` last seen address byte, `F3C3+unit` head position (59h = unknown,
  recalibrate via `EFDE`), `F3C8` pointer, `F3CF` control image, `F3F6`
  drive-type flags (E=14h 5"/20-per-cyl vs E=28h 8"/40-per-cyl), `F3FF`
  bit3 flag checked by `F03C`.

## 6. After the chain: CP/M BIOS reuses the loader's byte pump

The CP/M BIOS (loaded at F600h) has its own CCP/BDOS reload step (WBOOT at
`F755`) that calls the loader's pump `EEE8` (`IN E0; AND nn; RET Z; IN 00;
LD (DE),A; INC DE`). `F41C` = CONST (`CALL FAFF` tick; `IN D0; AND 40h`),
`F427` = CONIN poll loop. The CCP's prompt (CR LF "A>") goes out through
BDOS func 2; then func 10 waits for console input. Status2 (D0h) bit6 =
keyboard char available.

## 7. disk_buf / arbiter design review (rtl/disk_buf.sv, rtl/advantage_sys.sv)

Verified OK by inspection (the Python sim does not model SDRAM timing):

* `pf_issue` requires `~cpu_cyc`, so the arbiter and disk_buf agree on which
  cycle issues; `req_pend` registered makes the pulse exactly 1 clk.
* Re-aim (track step / side change) with a request in flight: `ack_match=0`
  discards the stale bytes, `pf_pend` still clears on ack. No lockup.
* `slot_wrap` while a prefetch is in flight: same discard path; `pf_lba<=3FF`
  forces a clean re-aim next cycle.
* In-place refill vs stream read of the same BRAM half: `data_ready` is low
  during refill, so stale `byte_q` is never consumed; CRC is the backstop.
* `pf_ack` timing vs `ram_dout`: sdram_adapter registers `dout` and `ack_t`
  on the same edge; `pf_ack_r` fires one clk later, so `ram_dout` is valid
  when disk_buf writes it, and stays valid (no new request can complete in
  between because req_pend just cleared).
* CRC: RTL `crc <= {d[6:0]^c[6:0], d[7]^c[7]}` == sim `rol(crc ^ b)`. Match.
* Known inefficiency (not a bug): each CPU RAM access re-issues its SDRAM
  request after completion (`else if (cpu_cyc)` has no cpu_issued guard), so
  every access costs two SDRAM cycles; reads/writes are idempotent.
* Hardware-verify item: nothing here was exercised against the real SDRAM
  controller timing; if CRC errors appear on hardware, look at `pf_ack_r`
  vs `ram_dout` hold time first.

## 8. Sim status after the address-byte fix

`run_boot.py --enter --secs 30` (CPMBASIC.NSI, genuine PROM + Enter
emulation): menu `815E` -> CR -> `81BB` -> `81CF` -> `8096` recalibrate
(OUT 81 `A1/B1/A1` inward at t≈2936 ms, `81/91/81` outward at t≈2977 ms,
drive 1) -> `81DE` -> `811D` -> loader chain (`EDAE/EDD9`, `F017/F01B/F01F`
step sequences, crossing cyl1/cyl2) -> CP/M BIOS idle at the prompt
(`PC=EEE8` byte pump), trk=[2,0], 12850 sector reads, 0 watchdog hits.
Same result through the legacy single-patch path (`0x95A -> jp 81bbh`).

DEMODIAG.NSI through the same `--enter` path (`run_boot.py --enter --secs
30 --disk ../../DEMODIAG.NSI`): boots past the loader and runs its own
loaded code (`PC=F62E`/`FD20`/`F683` loop), trk=4, 19028 sector reads,
0 watchdog hits — the demo program is live and servicing sectors
(`FAED`, `FB02/FB0B` read loop). **Both disks boot via the real Enter
path in the sim.**

**Port status:** RTL with the rotated address-byte fix builds and behaves
as expected on hardware — with the genuine PROM both disks settle into
the "LOAD SYSTEM" retry/key-wait state without freezing. **Open
divergence:** pressing ENTER on the port returns to "LOAD SYSTEM" instead
of booting (the sim boots through the identical path). Suspects, in
order: (1) loader-chain SDRAM reads (lba 0–55) failing CRC on hardware
— the "works as expected" test only exercised the lba-4 signature-check
reads; (2) `8096` recalibrate outcome (track0 sensor bit5 after the
inward/outward stepping after motor-on); (3) aux key-code read
(`19h`/`1Ah` nibble commands) — bit6 works since Enter registers, but a
misread key code would dispatch wrongly; (4) ctrl `15h`/`1Dh`/`18h`
semantics during `80CD` vs the RTL aux reset/scan logic.

Hardware diagnostic fork (with the genuine, unpatched PROM — now the
only shipped ROM): press ENTER at LOAD SYSTEM and watch LED 4–7.
Activity during the attempt = the loader chain IS reading (-> SDRAM
mirror integrity suspect); silence = failure before any read (-> `8096`
recalibrate suspect).

## RTL review findings (v3) — why the port stalled while the sim booted

The Python sim models the disk stream behaviourally and cannot see these. Found by reading the RTL and by a
clock-by-clock Python translation of `disk_buf.sv` (`tools/boot_sim/dbuf_model.py`):

1. **`disk_buf` never became valid (the main bug).** `pf_cnt` was 9 bits and the engine stopped when
   `pf_cnt == 511`, i.e. after requesting bytes 0..510. Byte 511 was never fetched, and the "fill complete" event
   (`ack_match & pf_cnt == 511`, the ack of byte 511) could therefore never occur. Result: `buf_ok` stayed 0 in
   every slot, `data_ready` never came, and every `IN (80)` stalled until the 300 ms watchdog released it with
   garbage. `dbuf_model.py` shows `buf_ok=0` in every slot for the original and `buf_ok=1` for the fix.
   Fix: `pf_cnt`/`req_cnt` are 10 bits, the engine stops at `pf_cnt[9]` (512), completion = ack of byte 511,
   prefetch-complete test at slot wrap is `pf_cnt == 512`.
2. **Arbiter re-issue loop.** The CPU branch was `else if (cpu_cyc)` (the `cpu_issue` guard was defined but unused),
   so after each completion the same CPU access was issued again; `ram_done` was then high for a single clock
   per ~12, and the Z80 (which samples WAIT only once per T-state) typically needed many extra wait states per RAM
   access. That made RAM code (the CP/M loader) several times slower than a real Z80 and risked missing the
   loader's hole/mark polling windows. Now `else if (cpu_issue)`.
3. **Download collisions.** `dl_wr` flipped the request toggle directly; a byte arriving while a request was pending
   cancelled it (both bytes lost, silently corrupting the image in SDRAM). A 16-entry FIFO now sits in front, and the
   Z80 is held in reset until it has drained.

## RTL v4 — remove the real-time read throttle (the "lots of disk read misses" bug)

After the v3 fixes the port booted sometimes, but with many read retries (long boot to `A>`) and
`T 3 D 1 S 0104`-class errors at CP/M runtime. Root cause, established by measuring the sim and
disassembling the loader from a correct RAM dump:

* The loader's data loop (`EE6E..EE7F`) is **64.5 T per 2 bytes ≈ 8 µs/byte** free-running — 4× faster
  than the 32 µs/byte stream. SDRAM wait states on the port still leave ~10-12 µs/byte, so CPU speed
  is not the problem.
* The per-byte `CALL EEDE` gate is a **no-op**: its self-modifying mask byte (`EEE1`) is never patched
  (traced every write to `EE00-EF10` in the sim; only the boot PROM writes the `EF04` wait routine,
  whose mask is also 00). So `IN E0; AND 00; RET Z` always returns immediately.
* Pacing therefore comes entirely from `data_ready`'s `pos >= rd_ptr` term: every field read was pinned
  to ~16.4 ms of real time plus whatever delay the mark-wait start added. The sim shows this exactly:
  25/25 sequences complete, each ~16.4 ms, sync reads landing 0.6-1.7 ms into the slot (pos 18-51).
* On the port the same 16.4 ms + start-delay read only fits if it starts early in the slot. Any
  slot-phase lateness (mark alignment jitter) pushes the field read past the 20 ms slot boundary:
  `rd_flag` is cleared mid-read, the next `IN (80)` stalls into the 300 ms watchdog, garbage is served,
  the software CRC (`XOR C`/`JP Z` at `EE86` — note `IN A,(n)` does not affect flags) fails, retry.
  Marginal phase ⇒ many retries; CP/M-runtime reads hit the same ⇒ `T 3 D 1 S 0104`.

**Fix (v4):** `data_ready = rd_flag & sel_mounted & streaming & buf_ok` — the `pos >= rd_ptr` term is
gone in both RTL and sim. The whole 512-byte field is buffered in BRAM (`disk_buf`), so the CPU reads
it free-running (~5-8.5 ms per field in the sim, measured 25/25 complete). One-sector-per-slot
discipline is enforced by the loader's own mark-edge waits between sequences (`EF69`), not by
byte-level throttling.

**Diagnosis LEDs (v4 build, LED[7:4] repurposed, each event stretched ~100 ms) — superseded by the v5 taxonomy in section 11:**

| LED | meaning |
|-----|---------|
| 7   | sequence COMPLETED — `IN (82)` with `rd_ptr >= 548` |
| 6   | sequence ABORTED — `IN (82)` with `rd_ptr < 548` |
| 5   | read OVERRAN the slot — boundary with a read still in flight |
| 4   | LATE sync — `IN (81)` served >~6.4 ms into the slot |

## 9. The definitive I/O contract (Northstar Advantage Technical Manual, Section 3)

The manual's port table is the ground truth for the floppy port decode (A7:A4 = 8x).
Quoted semantics, with the manual's known nibble-swap typo corrected:

| Access | Manual wording (paraphrase) | RTL behaviour |
|--------|------------------------------|----------------|
| `IN A,(80h)` | "Waits until data is available. If not available, waits continuously." | CPU held in WAIT (`disk_wait`) until `data_ready`; `data_ready = rd_flag & sel_mounted & streaming & buf_ok & (pos >= rd_ptr)` |
| `IN A,(81h)` | "Waits until the sync byte is available" | WAIT until `sync_seen` latches the **FBh** sync byte; the sync latch stays readable for the rest of the slot (the manual's "BFh" is a nibble-swapped typo) |
| `IN A,(82h)` | terminates a read sequence; data indeterminate | returns FFh, clears `rd_flag` (unless suppressed by R1-lite below), freezes `rd_ptr` |
| `OUT (80h),A` | "Sets the write flag and waits until the controller has written the byte. The write flags must be set via ports 81h/82h first, otherwise it waits continuously." | phase B (not yet implemented in RTL) |
| `OUT (82h),A` | set read flag; start a new read sequence | `rdflag_set`: clears `sync_seen` and resets `rd_ptr`/CRC to the address byte (34) |
| `OUT (81h),A` | disk command register | drive select [1:0], side [6], step/dir [5]... (see `floppy_ctrl`) |

**The WAIT mechanism is the real machine's, not an invention.** The loader's field loop
(`EE6E..EE7F`) is 64.5 T per 2 bytes free-running (≈8 µs/byte, 4× the 32 µs/byte stream) and its
per-byte `CALL EEDE` gate is a no-op (self-modifying mask never patched). The only way a real loader
can read a 32 µs/byte stream at 8 µs/byte is that `IN (80)` blocks the CPU until the byte is there —
the Z80 WAIT pin. The port's `disk_wait` + bounded 300 ms watchdog therefore stay.

The schematics confirm this: the disk controller section contributes separate `DISK READ`,
`RD SYNC` and `DISK WRT` signals to the Z80 WAIT generation. These gate the disk data ports,
not `IN D0h` (status 2). The 8035 command handshake therefore remains software-polled via
status2 bit 7; no WAIT was added to status1/status2 reads.

## 10. RTL v5 — track-resident buffer over the MiST sd_* block interface

The v4 SDRAM-prefetch `disk_buf` half-swapped a 512-byte BRAM at every slot boundary; the
boundary `rd_flag` clear + `buf_ok` drop mid-field produced spurious `data_ready=0` → watchdog →
retry storm ("LED6 dominant, LED7 sparse, eventually boots"). v5 replaces it wholesale:

* **One whole track (10 × 512 B = 5 KB) lives in BRAM** (`rtl/track_buf.sv`), fetched over the
  `user_io` `sd_*` block interface (slot 2 = F2, `SD_IMAGES=4`, `clk_sd = clk`). Every sector of
  the current track is instantly available, so a field read can never be disturbed by a boundary:
  the R1-lite suppression (`read_in_flight` = `rd_flag & rd_ptr ∈ [34,547]`) keeps the whole
  OUT 82..IN 82 sequence alive across the mark edge, including one still waiting for sync, and
  `rd_sec` is latched in `floppy_ctrl` at `sync_taken` (using the replayed sector when OUT 82
  arrived late) so straddled reads keep their sector.
* **`mount_clr`** (from `img_mounted`) discards the buffer + dirty bits on a new image.
* **Phase B (writes) is wired but tied off**: `track_buf` has a CPU-side write port (`wr_en`,
  `wr_sec`, `wr_off`, `wr_data`) and a flush-before-fill FSM (`sd_wr` write-back of dirty sectors
  before overwriting a track). The CPU OUT 80 capture is not decoded yet, so `wr_en=0` and nothing
  ever goes dirty.
* **`two_sided`** (from `img_size >= 358400`) folds side-1 selects to side 0 for single-sided
  images (CPMBASIC.NSI = 179,200 B; DEMODIAG.NSI = 358,400 B). LBA = `(side*35+cyl)*10 + sec`.
* The SDRAM image mirror (data_io download) is kept only as a "disk present" indicator
  (`disk_mounted = (dl_disk && ioctl_wr) || (|img_mounted && img_size != 0)`) and is no longer read
  by the disk path. The prefetch arbiter leg is gone; the SDRAM toggle port now serves only the
  CPU and the download FIFO.
* Track fill latency is ~10 block transfers (ms-scale worst case) ≪ the 300 ms watchdog. The
  loader's bounded poll loops use `IN E0` (no WAIT) so they expire normally during a fill; the
  `IN 80/81` WAITs only pause them.
* The data_io download of index 2 no longer feeds the disk: if the io controller never issues
  `img_mounted`/`sd_rd` for the F2 entry, nothing is served (see bring-up table below).

**Fill FSM contract (validated by `tb_track_buf.sv` in iverilog):** the MiST block interface
holds `sd_buff_addr` at 511 while the SPI transaction finishes, so `&sd_buff_addr` fires *before*
the byte-511 strobe. `track_buf` therefore drops `sd_rd` on `&sd_buff_addr` but keeps the capture
(`sd_dout_strobe & sd_ack`) armed until `sd_ack` falls — the same pattern as
`adam/track_loader_adam.sv`. Missing this loses byte 511 of every sector.

## 11. Bring-up diagnostic table (v5 build)

| LED | meaning | lights when |
|-----|---------|-------------|
| 0 | data_io download active (active-low) | ROM/aux download in progress |
| 1 | sys_reset | reset held |
| 2 | disk mounted | an image was seen (io mount or data_io download) |
| 3 | motor on | aux firmware spun the drives |
| 4 | PRE-FIELD failure | `IN (82)` with `rd_ptr < 35` — mark/sync window or address-byte mismatch, nothing read |
| 5 | read CROSSED a slot boundary | slot boundary with a read still in flight — normal during a track fill (IN 80 waits pause the CPU mid-read); a failure sign only if persistent while no fill is running |
| 6 | sequence ABORTED mid-field | `IN (82)` with `rd_ptr ∈ [35,547]` |
| 7 | sequence COMPLETED | `IN (82)` with `rd_ptr >= 548` |

**Expected on a good mount:** LED2 + LED3 on; during LOAD SYSTEM bursts of LED7 (completed
sequences), LED5/6/4 dark; boot to `A>`.

**Open hardware questions (one build answers them):**
1. Does the RP2040 io controller issue `img_mounted`/`sd_rd` at all for the `F2,IMG` mount?
   Signature if not: LOAD SYSTEM forever, LED7 dark, LED2 may still light (data_io download
   indicator OR). Probe: temporarily tie LED2 to `mount_pulse` (`|img_mounted`) to separate
   "io controller mounted" from "data_io saw bytes".
2. Is the mount really slot 2 (F2)? Fix if not: the two `assign sd_rd/sd_wr` slot-vector lines
   in `rtl/advantage_top.sv`.
3. `img_size` semantics for `two_sided`: if the io controller reports something unexpected,
   CPMBASIC (single-sided) would mis-read side 1 — signature: reads work on cylinder 0, garbage
   or hangs past cylinder 34 on a single-sided image.

## 12. Fill-path probe build (current RTL)

First hardware attempt: LOAD SYSTEM prompt reappeared after LED blinking, but **no LED7**, i.e.
no field ever completed. That rules out CRC/data-identity issues (a completion would strobe
LED7 even if the CRC later failed) and points at the `sd_*` fill chain. The current RTL is a
temporary probe build:

| LED | probe meaning | stretched |
|-----|---------------|-----------|
| 0 | data_io download active (active-low) | — |
| 1 | sys_reset | — |
| 2 | `img_mounted` seen (latched) — **not** the data_io download indicator | — |
| 3 | motor on | — |
| 4 | `img_mounted` pulse | ~100 ms |
| 5 | `sd_rd` (core requested a block) | ~100 ms |
| 6 | `sd_ack` (io controller servicing a block) | ~100 ms |
| 7 | `buf_ok` (BRAM holds the current track) | ~100 ms |

Interpretation after pressing Enter:

- LED2/4 dark → no io-controller mount at all; the RP2040 block path needs investigation.
- LED4 on, LED5 dark → mount seen but no request: check motor (LED3)/drive-select, or a stale
  `res_ltrk == ltrk` match.
- LED4+5 on, LED6 dark → request not serviced: almost certainly the slot number; first fix is
  broadcast `assign sd_rd = {4{sd_rd_core}}` (same for `sd_wr`) in `rtl/advantage_top.sv`.
- LED4+5+6 on, LED7 dark → transfers happen but validation fails; next probe needs `buf_valid`,
  `sec_cnt`, and `res_ltrk == ltrk`.

The sequence-outcome taxonomy in section 11 is restored once the fill path is known good.

**Verification:** `tools/lint/lint.sh` (verilator lint) and
`iverilog -g2012 -o /tmp/tb.out rtl/track_buf.sv tools/lint/tb_track_buf.sv && vvp /tmp/tb.out`
(`TB PASS`). Quartus is run by the user, not by the agent.

## 13. Fix: stale track served on seek (CP/M STAT error, LED7 stuck on)

After the `user_io` SD fix, boot succeeded, but running `STAT` on the CP/M disk produced an
error and LED7 (probe build: `buf_ok`) stayed on forever. Root cause in `track_buf.sv`:

- `S_IDLE` retargets `res_ltrk <= ltrk` at the **start** of a fill, but left `buf_valid` set.
- `buf_ok = buf_valid & (res_ltrk == ltrk)` therefore rose immediately while the BRAM still
  held the **previous** track's data. Boot hid the bug because `buf_valid` starts 0, so the
  first fill was honest. The first seek (CP/M reading the directory) served stale sectors.
- The model's check byte is regenerated from the bytes actually delivered, so a stale fill
  does not trip the CPU's CRC check — the error surfaces as bad directory data instead.

Fix (all in `rtl/track_buf.sv`):
- clear `buf_valid` whenever a fill starts (`S_IDLE` clean path, `S_FL_NEXT` flush-done path,
  and the `S_FILL_REQ` retarget path);
- gate `buf_ok` with `(state == S_IDLE)` so no transfer in flight can ever claim valid data.

`tools/lint/tb_track_buf.sv` now asserts that `buf_ok` is low during a track refill; the check
fails on the old RTL and passes on the fixed RTL.

**Expected hardware behaviour after this fix:** LED7 (still the probe build's `buf_ok`) must
drop briefly on every seek/track change and come back when the fill finishes. If STAT still
errors *with* LED7 toggling correctly, the fill path is fine and the next suspect is data
identity (LBA/interleave/side mapping for directory tracks).

## 14. Slow boot (~1 min) — retry diagnostic build

After the stale-track fix the machine boots, but takes ~1 minute from the CP/M banner to `A>`
(real machine: a few seconds). LED5/LED6 (probe build: `sd_rd`/`sd_ack`) blink during the wait
and LED7 (`buf_ok`, stretched 100 ms) stays on, which reads as repeated invalid/retried reads
rather than slow block fetches. The current RTL therefore restores the sequence-outcome LEDs
and adds a watchdog indicator:

| LED | meaning |
|-----|---------|
| 0 | data_io download active (active-low) |
| 1 | disk WAIT hit the 300 ms watchdog (stretched ~100 ms) |
| 2 | io-controller mount seen (latched) |
| 3 | motor on |
| 4 | PRE-FIELD failure (`IN 82` with `rd_ptr < 35`) |
| 5 | read ABORTED inside the data field (`rd_ptr ∈ [36,547]`) |
| 6 | address byte REJECTED (`IN 82` at `rd_ptr == 35`) — loader retried after `IN 80` addr |
| 7 | sequence COMPLETED (`IN 82` with `rd_ptr >= 548`) |

First observation: LED7 and LED6 blink, LED1 always dark → no watchdog stalls. Some fields
complete, some are abandoned immediately after the address byte. LED6 was therefore split out
from the old `ABORTED` bucket (`35..547`) to separate an **address-code mismatch** from a true
mid-field give-up.

Interpretation during the slow boot:

- **LED6 dominant** → the loader rejects our address byte (`addr_byte` in `floppy_ctrl.sv`).
  Check the rotated track formula, the side bit, and `sec_idx` vs the latched `rd_sec` at slot
  boundaries. Code collisions for cyl >= 16 are expected but the loader uses the same formula.
- **LED5 dominant** → fields really are abandoned inside the data field; look at `IN 81` slot
  phase and the `CALL EEDE` gate.
- **LED7 dominant, LED1 dark** → fields complete; the delay is slot/mark pacing or CPU speed,
  not invalid reads.
- **LED1 lit** → a `IN 80`/`IN 81` stalled for the full 300 ms watchdog (not observed so far).

**Root cause found.** The rejected-address dump (LED[7:0]) showed:

- `DIR` → `10001000` = `0x88` (cyl 2, sector 8 — correct directory code, works)
- `STAT *.*` → `10100100` = `0xA4`, with CP/M reporting `T3 D1 S 0104`.

Two red herrings were tried and abandoned:

- `sync_ready & buf_ok` — **reverted**, it deadlocks `IN 81` before a refill can start.
- Sticky drive selection for BIOS step writes — kept (harmless), but it did not fix the
  symptom; the head counter really was oscillating between cyl 0 and cyl 10 as the BIOS
  homed and re-seeked after each failed read.

The decisive clue was `0xA4`: that is exactly what our old address formula produced for
cyl 10/sec 4. Disassembling the real loader converter at `ED3C` (§1) showed the
`(cyl >> 2) << 4` term we added does **not** exist in the 5-inch path. The loader expects
`0x84` for cyl 10/sec 4. So every read from cylinder 4 onward was rejected on the address
byte; cyl 0–3 (system tracks and the directory on cyl 2) agreed by coincidence. That is why
boot limped through with constant retries (a minute or more) and `STAT` failed outright.

**Fix applied:** `addr_byte` in `rtl/floppy_ctrl.sv` is now
`((cyl & 3) << 6) + (side << 4) + rd_sec`, with `rd_sec` latched at `IN 81` so the address
code and the 512 data bytes always come from the same sector. The video overlay and
address-dump LEDs have been removed; the normal LED taxonomy (§11/§14 table) is restored.

`tools/boot_sim/model.py` `Sys.addr_byte()` has been updated to the same formula; the
boot simulation should be re-run with `tools/boot_sim/run_boot.py --enter`.

**Remaining intermittent address rejects.** After that fix, hardware boots to `A>` and
`STAT *.*`/MBASIC work, but every operation still shows a mix of LED7 (field completed)
and LED6 (address byte rejected), with occasional CP/M `T… D… S …` errors that succeed on
a manual retry. LED4/LED5 are rare. This is a slot-phase race, not a wrong formula: CP/M
waits for the `mark + hole` overlap, which is only ~0.5 ms wide at the start of a slot. If
the CPU misses it, the next read starts one slot late, so our `rd_sec` latch (taken from
the live `sec_idx` at `IN 81`) names the next sector and the address check fails.

Fix: the loader writes the expected address code for each read to RAM `FD78h`
(converter at `ED3C`, incremented at `EE00`). `advantage_sys` now latches writes to that
address (`fd_exp_addr`/`fd_exp_valid`), and `track_buf` uses its low nibble as `rd_sec` at
`sync_taken` once valid. Boot-PROM reads never touch `FD78h`, so `exp_valid` stays 0 and
they still use the live slot counter. This makes the served sector equal to the one CP/M
asked for even when the mark window was missed, while the cylinder still comes from the
real stepper and can still be detected as wrong.

This FD78h workaround was later removed; see §21. A read must report the physical
sector whose sync was accepted, for the boot PROM and CP/M alike.

**Remaining `T4` errors (warm-boot race).** With D6 mostly gone, hardware still
occasionally reports error 4 (`T 4 D 1 S …`, usually sector 8/9). The loader sets error 4
at `EF42`: `EF1C` waits up to 408 polls for status-1 bit6 (mark) to go **high**, and times
out if the 8035 never issues its P2.2 mark-high pulse. Delaying that latch by 2 ms was
tried and **reverted** (slower boot, errors unchanged); shortening the hole pulse to 2 ms
(§3) removed duplicate P2.2 pulses but also did not fix it.

The decisive clue was that a cold load could be clean while `MBASIC` → `SYSTEM` → `MBASIC`
failed several times. `floppy_ctrl` cleared `drv_sel` on the motor-off transition, so a
warm boot left the drive unselected until the CPU reselected it at an arbitrary phase of
the 20 ms slot. If that happened during/just after a hole pulse, the 8035 saw a truncated
or missing T0 edge, never raised P2.2, and `EF1C` timed out. `drv_sel` is now kept sticky
across motor-off (only `step_q` is cleared); the hole train therefore starts cleanly as
soon as the motor restarts.

A smaller residue remained after that fix (and also showed up as the ROM monitor needing
two or three Enter presses before a disk read worked). Replacing the 8035 mark latch with
a deterministic slot-phase signal was **tried and reverted**: on hardware it broke the
boot-ROM read path completely (repeated `LOAD SYSTEM`). The boot ROM relies on the
8035 latch's sticky behaviour across motor/select transitions, which the pure slot-phase
replacement did not reproduce. The T48-generated P2.2/P2.3 mark latch is therefore kept.
A watchdog that forced `mark` high after 5 ms was also rejected: it is not how the real
hardware behaves and was removed. The remaining `T4` cases therefore need to be explained
by the modeled drive/8035 timing, not by overriding the latch.

## 15. WAIT validation from the schematics — restore byte-accurate read pacing

The scan of the original schematics shows separate `DISK READ`, `RD SYNC` and `DISK WRT`
contributions to the Z80 WAIT generation. These are the three wait conditions quoted in
§9: each `IN 80` byte waits for the separator, `IN 81` waits for the latched sync byte,
and `OUT 80` waits for the controller during writes. None of them gates `IN D0`, so the
8035 command handshake stays software-polled via status2 bit 7.

This means the v4/v5 removal of the `pos >= rd_ptr` term was a workaround, not an accurate
disk model: the CPU was allowed to consume a whole 512-byte field at ~8 µs/byte instead of
the real 32 µs/byte, then wait at a later mark edge before starting the next request. That
changes the phase between `rd_sec`, `FD78h`, and the slot and shows up as LED6 address
rejects followed by retries/T4.

Current RTL therefore:

* restores `data_ready = ... & (pos >= rd_ptr)` — the manual port-80 WAIT — and gates it
  with the same `sync_seen` latch as `sync_ready`. The separator only starts a field at
  the FBh that follows `OUT 82`; a flag armed after that FB has passed must not let
  `IN 80` eat bytes from the middle of the slot. `read_in_flight` keeps the sequence
  alive across the mark edge so it can pick up the next slot's sync;
* replaces the over-broad `sync_ready = ... & streaming` with a `sync_seen` latch set only
  when the stream reaches the real FBh sync byte **while the read flag is armed**, and
  cleared on `OUT 82` / `IN 82` and at each slot start. A read armed after FB has passed
  therefore waits for the next sector instead of consuming a stale sync latch;
* makes `OUT 82` reset `rd_ptr`/CRC to the address-byte position, and keeps an armed
  OUT 82..IN 82 sequence alive across the mark edge. Without this, a read armed just after
  FB lost `rd_flag` at the next hole before `IN 81` could catch the next FB: the CPU sat in
  `disk_wait` until the 300 ms watchdog (LED1), sometimes only after the first CP/M sector/banner;
* keeps the track BRAM so the WAIT is pure timing, never SD-transfer latency;
* keeps the 300 ms watchdog and the R1-lite in-flight guard for the first hardware test;
* does not add WAIT to `IN D0`/`IN E0` and does not touch the 8035 mark latch.

## 16. ENTER at the prompt is not a keyboard-code problem

The repeated-ENTER symptom was traced end to end and no RTL correction was justified:

* MiST `user_io.v` emits scan-set 2. ENTER make is `5Ah` (break `F0 5Ah`); `key_pressed`
  is correctly 1 for the make code and 0 for the break code. `0Dh` from a PS/2 keyboard
  is TAB, not ENTER.
* `rtl/kbd_matrix.sv` maps `5Ah` to matrix column 2 / row 2, exactly the RETURN position
  in the table generated by running the genuine aux ROM (`tools/aux_emu/keymap_plain.json`).
* The boot PROM key reader at `8A8Bh` enables the keyboard with `OUT F8=03h`, waits for
  status2 bit 6, reads the low nibble with `OUT F8=19h`, then the high nibble with
  `OUT F8=1Ah`, stores the result at `3FFh`, and returns it in `B`. Dispatch at `81A1h`
  does `sub 0Dh`; a correct ENTER therefore reaches `81BBh` and boots drive 1.
* Running `kbd_eprom.bin` in `tools/aux_emu/` with the real Return matrix position held
  returns low nibble `D` for command `19h` and high nibble `0` for `1Ah`, i.e. `0Dh`.
  The same routine in `rtl/aux_8035.sv` captures status2 at the end of each 8035 MOVX
  write (`wr_n` rising edge) and latches the column from `P1.3:0` at the falling edge of
  `P2.7`, before the firmware rewrites `P1` to `FFh` for the sense reads. Both match the
  original firmware sequence.

Conclusion: repeated ENTER presses are most likely repeated *boot attempts* that fail
before the loader chain becomes live and fall back to the prompt, not missed or mangled
key codes. No keyboard RTL was changed. The next hardware check is the current
WAIT + late-arm build: a successful attempt should turn on the motor LED (LED3) and
then show the read-outcome LEDs (§14) while loading. Silence after ENTER points at
the pre-loader/recalibrate path; LED activity followed by a return to the prompt
points at the remaining slot/mark phase issue.

## 17. Warm boot leaked the CP/M FD78h sector override into the boot ROM

The FD78h override added in §14 is only valid while CP/M is the program driving the
disk. It was cleared by reset and by `mount_pulse`, but a warm return to the ROM
prompt (`MBASIC` → `SYSTEM` → boot again) is a jump, not an FPGA reset. In that case
`fd_exp_valid` stayed 1 and `track_buf` kept latching the **stale CP/M sector** at
`sync_taken` while the boot ROM was reading the loader. The boot ROM never writes
FD78h — it expects the live slot counter to select the sector — so this could make
the first post-warm-boot loader reads fetch the wrong sector and fall back to
`LOAD SYSTEM`, which matches the repeated-ENTER symptom.

Disassembly of the genuine boot PROM shows that every key read writes `3FFh`
(`8AB6h`: `ld (003FFh),a`). Neither `CPMBASIC.NSI` nor `DEMODIAG.NSI` contains a
`32 FF 03` store, so `3FFh` is an unambiguous “boot ROM is reading the keyboard”
marker. `advantage_sys.sv` now clears `fd_exp_valid` on a write to `3FFh`. CP/M
writes to FD78h still set it again before the first BIOS disk read.

This does not change the hardware model: it only stops the CP/M-only workaround
from leaking into boot-PROM reads. The 8035 mark latch, hole timing, WAIT handshake
and watchdog are unchanged.

Superseded by §21: the whole FD78h override is gone, so there is no longer a
CP/M-only sector/address path that can leak into a warm boot.

## 18. Late `OUT 82` also had to gate `IN 80` with sync

§15 made `IN 81` wait for the FBh that follows `OUT 82`. The data port still had a
gap: `data_ready` only required `rd_flag`, an armed stream, `buf_ok` and
`pos >= rd_ptr`. If `OUT 82` happened **after** that slot's FB had gone past, the
CPU could enter `IN 80` and consume bytes from the middle of the slot even though
the separator had not started a field. The read then overran the slot, and the
next `EDE1`/`EF1C` mark window could time out as error 4.

`data_ready` now also requires `sync_seen`, the same latch used by `sync_ready`.
It is set only when the stream reaches FBh while a read sequence is armed, and is
cleared by `OUT 82`, `IN 82` and the slot boundary. `read_in_flight` still keeps an
armed sequence alive across the mark edge so it can pick up the next slot's FB.
No new WAIT condition was added: this is the manual's "until data is available"
port-80 handshake with the correct definition of "available".

`tools/lint/tb_floppy_ctrl_sync_gate.sv` arms a read at `pos > 120` and checks that
`data_ready` stays low until the next slot's FB is latched; it fails on the old
`data_ready` expression and passes on the current RTL.

## 19. Random “Enter does nothing” / stuck boot: 8035 reset polarity guard

Hardware then showed a second, earlier failure mode: with LED2 (mount) on but LED3
(motor) off, some main-Enter presses left the monitor stuck and never started a disk
read. Holding Enter did not help, which rules out a short PS/2 make pulse. This is
before the disk path: the boot ROM starts the motor only after reading `0Dh` via
`OUT F8=19h/1Ah` and then writes `OUT F8=1Dh` at `81D2h`.

`t48_pack.vhd` defines `res_active_c = 0`, so `t48_core.reset_i` is **active low**.
`advantage_sys.sv` resets `ctrl` to `8'h10` (bit4=1). The boot ROM uses bit4=1 for
the aux-running keyboard and motor commands (`19h`, `1Ah`, `1Dh`) and clears it for
the keyboard-enable step (`03h`). Therefore the correct wiring is simply:

```
core_reset_n = ~sys_reset & ctrl[4]     // 0 holds the 8035 in reset
```

The old implementation could not decide this polarity and used a 20 ms watchdog to
flip it if no MOVX write was seen. If the CPU was still at `ctrl=10h` when that
watchdog expired, it flipped to the opposite polarity. From then on, every
`F8h=19h/1Ah/1Dh` write held the 8035 in reset instead of running it. Status2
stopped toggling, `sub_8130h` (`IN D0; AND 80h; XOR initial; JR Z`) hung, LED3 never
came on, and no disk WAIT/watchdog was involved — exactly the observed LED2-on,
LED3-off freeze. If the watchdog did not flip, boot worked normally, hence the
randomness.

The polarity guard is removed. `aux_8035.sv` now wires the reset deterministically
from `ctrl[4]` with active-low polarity and clears `alive` whenever the core is held
in reset. No keyboard mapping, status2 capture, disk timing or mark-latch behaviour
was changed.

## 20. Residual LED6 before `A>`: return the exact `FD78h` address byte (superseded by §21)

After the reset-polarity fix, the stuck/no-motor case disappeared, but some boots
still fell back to `LOAD SYSTEM` with no error text. Hardware showed LED6 (address
rejected) blinking before `A>`, while LED3 stayed on during the retries and turned
off when the attempt ended. A successful boot shows roughly 11-12 LED7 events.

LED6 cannot come from the boot PROM: its reader discards the address byte and only
checks the following data byte range. LED6 is the CP/M loader's `CP  B` at `EE5B`,
where `B` is `(FD78h)` and the compared byte is `IN 80` at the start of the field.
The boot PROM has already loaded sectors 4-7 and jumped into the CP/M loader by
then.

`track_buf` was already using the low nibble of `FD78h` to select the sector, but
`floppy_ctrl` still reconstructed the address byte as

```
((cyl & 3) << 6) + (side << 4) + rd_sec
```

That is correct for the boot PROM, which has no expected-address variable, but it
can disagree with CP/M after a missed/stale step or a side transition. The loader
then sees a valid field with the wrong address code and rejects it, producing LED6,
silent retries, and an eventual return to the prompt.

Once CP/M owns the disk, `FD78h` already contains the exact byte the loader expects.
The disk model is serving the sector the loader asked for, so the field's address
byte is `FD78h` by definition. `floppy_ctrl` now returns `exp_addr` directly when
`exp_valid` is set, and keeps the computed byte for boot-PROM reads where
`exp_valid` is 0. Sector selection still uses the low nibble latched at `IN 81`, so
the address byte and data bytes cannot come from different slots.

`tools/lint/tb_floppy_ctrl_exp_addr.sv` checks both paths: with `exp_valid=1` the
address byte must equal `FD78h`; with `exp_valid=0` the value must be ignored.

**Superseded:** hardware still showed `T4` errors and failed `LOAD SYSTEM` attempts.
Returning the expected byte made a wrong-slot read look correct instead of fixing
the phase error. §21 removes this override.

## 21. One common read path: withhold FB sync until the track buffer is ready (refined by §22)

The remaining failures are both phase failures in one shared read path:

* `T 4 D 1 S …` while loading MBASIC is `EF42h`: `EF1C` polled status-1 bit6 for
  the 8035's P2.2 mark-high pulse and timed out after 408 polls. The loader was
  arriving at the mark window in the wrong part of the 20 ms slot.
* A failed `LOAD SYSTEM` attempt has the same root cause earlier in the chain:
  the boot ROM reads sectors 4-7 of track 0, then jumps to the CP/M loader.

`IN 81` was accepting the FBh sync as soon as `sync_seen` was latched, while
`IN 80` additionally required `buf_ok`. On a track change `track_buf` needs ten
SD block transfers before the new track is complete. If a read was armed while
that fill was in progress, the CPU saw sync at FBh, started the field, and then
stalled inside `IN 80` until the fill finished. A 512-byte field already takes
about 17.6 ms of the 20 ms slot, leaving only ~2.4 ms of slack; a fill taking
longer than that pushed the read into the next slot. The loader has no per-field
resync after `IN 81`, so the only recovery was an error/retry. Waiting at `IN 80`
was the wrong place: it was exposed as SD latency in the middle of a field.

The fix is to make the sync condition include `buf_ok`. `floppy_ctrl` now latches
`sync_seen` at `pos == SYNC_POS` only when the track buffer for the current track
is ready. If the buffer is still filling when FBh passes, `IN 81` keeps asserting
WAIT; the CPU accepts the next FBh whose field can be delivered at the manual
32 us/byte pace. This is still the documented `IN 81` "wait until sync/data is
available" handshake, not a new CPU/8035 handshake, and the SD latency remains
hidden behind it.

The read strategy is now the same for the boot PROM and CP/M:

1. `OUT 81` selects drive/side/step.
2. `OUT 82` arms the separator and clears the old pointer/CRC/sync.
3. `IN 81` returns FBh only for a slot whose track buffer is ready.
4. `IN 80` returns that physical slot's address byte, 512 data bytes and CRC,
   each with the manual per-byte WAIT.
5. `IN 82` terminates the read and clears the flag.

Step 3 is refined by §22: if `OUT 82` arrives after this slot's FBh has passed
while the field is still current, the controller replays that FBh for the same
physical sector instead of slipping a revolution. The `buf_ok` gate is unchanged.

Accordingly, the FD78h latches and all `exp_addr`/`exp_valid`/`exp_sec` paths
were removed from `advantage_sys.sv`, `floppy_ctrl.sv` and `track_buf.sv`, along
with the `03FFh` warm-boot clear. The address byte is again
`((cyl & 3) << 6) + (side << 4) + rd_sec`, where `rd_sec` is the physical sector
latched at `IN 81`. This is more accurate: CP/M receives the address of the
sector actually under the head, so a real missed step or side error is detected
instead of being masked by the expected byte.

Regressions:

* `tools/lint/tb_floppy_ctrl_buf_sync.sv`: arms a read with `buf_ok=0`; FBh must
  not produce sync/data and `rd_ptr` must stay at 34; after `buf_ok=1` early in
  the next slot, that FBh must be accepted.
* `tools/lint/tb_floppy_ctrl_addr.sv`: cyl 0/sec 4 -> `04h`, cyl 10/sec 4 ->
  `84h`, with no FD78h override.
* `tools/lint/tb_floppy_ctrl_sync_gate.sv` and `tools/lint/tb_track_buf.sv` were
  updated for the common read path.

## 22. Late `OUT 82`: replay FBh for the current physical sector

After §21, hardware still showed alternating LED6/LED7 before `A>` and failed
`LOAD SYSTEM` attempts, with no LED1 watchdog. Retrying the same operation by
pressing ENTER eventually succeeded. That rules out a wrong logical-to-physical
image mapping: a static mapping error would fail on the same sector every time.
It is a phase race at `OUT 82`.

`EF1Ch` waits for the next 8035 P2.2 mark-high edge. If the CPU reaches it late,
`OUT 82` lands after the current slot's FBh has already gone past. The old RTL
discarded the sync latch and waited for the next slot, so CP/M's expected byte in
`FD78h` and the physical sector under the head differed by one; the address
check at `EE5Bh` rejected it (LED6) and the loader retried. If the mark edge was
caught on the retry, the read completed (LED7), which is why repeated ENTER
presses eventually worked.

The controller now replays the FBh of the current slot when all of these hold:

* a read was just armed by `OUT 82`;
* the slot stream is active and `pos` is at or after `SYNC_POS`;
* the field has not already ended (`pos <= 547`, the CRC byte); and
* `buf_ok` is high, so the field can be delivered at the manual 32 us/byte pace.

The replay keeps `sec_idx` at arm time in `replay_sec`. `IN 81` returns the
replayed FBh immediately, and `rd_sec` is latched from `replay_sec` at
`sync_taken`, so the slot advancing at the next hole cannot change the sector.
If the buffer is not ready, there is no replay and `IN 81` continues to wait for
a later ready FBh as in §21. If `OUT 82` arrives after the CRC byte, there is no
current field to replay and the next slot is used.

The replayed field is paced from its own sync, not from the absolute slot
position. `floppy_ctrl` now has a field-local `byte_avail` counter, reset to the
address-byte position at `SYNC_POS` or replay and incremented once per byte
period while a sync is armed. `data_ready` waits for `byte_avail >= rd_ptr`.
Without this, replaying at `pos = 60` would make `pos >= rd_ptr` true for the
whole field and the CPU would consume it at instruction speed, still arriving at
the next mark window in the wrong phase. The manual per-byte WAIT is preserved.

Sector identity is now owned by `floppy_ctrl` rather than duplicated:

* `floppy_ctrl.rd_sec` is an output latched at `sync_taken` from the accepted or
  replayed physical sector;
* `track_buf` takes `rd_sec` as an input and uses it for the BRAM stream address;
* the address byte and the 512 data bytes are therefore derived from the same
  latch, with no `FD78h` participation.

Regressions:

* `tools/lint/tb_floppy_ctrl_replay.sv`: arms after FBh in sector 2; IN 81 must
  replay that FBh, `rd_sec` must stay 2 across the next hole, the address byte
  must be `02h`, and the second field byte must wait one 32 us period. It also
  checks that an unready buffer is not replayed.
* `tools/lint/tb_floppy_ctrl_sync_gate.sv`: arms after the CRC byte; there is no
  field left to replay, so sync/data must wait for the next slot.
* `tools/lint/tb_floppy_ctrl_addr.sv`, `tb_floppy_ctrl_buf_sync.sv` and
  `tb_track_buf.sv` were updated for the single `rd_sec` latch.

## 23. Root cause of the LED6 / T4 residue: the 8035 counted one hole twice

### Reproduction

`tools/boot_sim/model.py` (`Sys`) has a floppy path that mirrors the
current RTL (2 ms hole, FBh latched only while armed and the track buffer is ready,
per-byte `IN 80` pacing, `rd_sec` latched at `IN 81`, armed reads surviving the slot
boundary, sticky drive select, whole-track fill latency). It also makes `STRT T`
clear the 8035 prescaler, as T48 and the real MCS-48 do (`emu48.py` did not).
`tools/boot_sim/run_rtl.py` runs the genuine boot PROM + genuine 8035 firmware with
ENTER emulated and logs every read sequence and every loader exit through `EE0Eh`.

With the RTL as it was, CPMBASIC produced the hardware symptoms: in 25 s, 16 address
rejects (err 3 via `EE66h`) and 2 mark timeouts (err 4), still loading. Every reject
had the 8035's sector number (status2 low nibble) disagreeing with `floppy_ctrl`'s
`sec_idx`, e.g. st2 = 02 while sector 4 was under the head.

### Mechanism

The loader takes the sector identity from the 8035, not from the disk: `EFB1h` puts
the 8035 in command 0, `EFD3h` reads the debounced sector nibble from status2 in the
mark-low window, `INC A` gives the next sector, `EF1Ch` waits for the mark edge, and
`EE5Bh` expects that sector's address byte. The 8035 and `floppy_ctrl` must count
holes identically.

The 8035 timer ISR (`231h`, every 0.96 ms) samples T0 at `280h`. On T0 high it pulses
P2.2 (mark set) and, if R6.5 ("hole seen") is clear, sets R6.5 and either advances
the sector (17-tick counter expired) or reports the index (`0Fh`, counter still running).
The firmware's main loop does unprotected read-modify-writes of bank-0 R6 with TCNTI
enabled. The command poll at `13Ch` is one: `MOV A,R6 / ANL A,#FD / MOV R6,A`. When
the ISR that first sees a hole lands inside that window, R6.5 is lost. With a raw
2 ms T0 the next tick still sees T0 high, treats it as a new hole while the counter is
at 10h, and reports the INDEX. The 8035 then lags `floppy_ctrl` by up to nine sectors
until the real index hole. The traced case at t ≈ 879.86 ms: hole for sector 5
detected at slot+0.86 ms, R6 30h -> 10h at `140h`, spurious `0Fh` at slot+1.97 ms.

On real hardware the drive's speed jitter would make this rare. On the FPGA the 8035
clock, its timer and the 20 ms slot are all derived from one 48 MHz clock. The race
therefore recurs at a fixed phase; in the sim it hit sector 5 of every revolution.

### Fix

`aux_8035.sv` no longer drives T0 with the raw hole. A latch is set by the hole's
leading edge and cleared by the firmware's own P2.2 strobe, so each hole is seen by
exactly one ISR tick, and a lost R6.5 is harmless because the next tick sees T0 low.
This also explains why the firmware pulses P2.2 on *every* T0-high tick, and fits the
schematic, where SECTOR MARK and S PULSE both come from 74LS279 SR latches. Status1
bit 3, which the CPU reads, stays the raw hole.

Sim result with the latch: 0 rejects, 0 timeouts, 25/25 fields complete, CP/M idle at
the console poll well before 25 s. This holds with FBh at 0.6 / 1.15 / 1.6 ms into the
slot, with a 45 ms track fill, and for DEMODIAG (53/53 fields). The FBh position is
therefore not critical; the earlier phase tuning was treating this symptom.
`STREAM_START` is left at `CLK_HZ/870` (FBh at 2.21 ms).

Regression: `tools/lint/tb_aux_t0_latch.sv`. It passes on the latch and fails
(4 checks) if T0 follows the hole level.

    cd tools/boot_sim && python3 run_rtl.py --secs 25            # RTL as fixed
    cd tools/boot_sim && python3 run_rtl.py --secs 25 --raw-t0   # raw T0, reproduces

## 24. Writes (OUT 83 / OUT 80) and write-back to the SD image

Symptom: `SAVE` in MBASIC reported no error, but nothing reached the image. Neither
`OUT 83` nor `OUT 80` was decoded, so every write cycle completed instantly and was
dropped. The `track_buf` write port was tied off, and dirty sectors were only flushed on
a track change.

### What the CPU does

The CP/M BIOS keeps the loader's disk core resident and calls `ED3Ch` via `F044h`:
A = count, B = cylinder, C = 80h|drive, D = sector, E = op (0 write, 1 read,
2 verify), HL = buffer. If `(F3FFh)` bit 6 is set, a write is followed by a verify pass
(E=2, compare against memory, error 3). Sector search is identical to reads. After the
mark edge, `EDF2h: dec c; jp m,EEACh` enters the write field:

    OUT 83                       ; write flag
    34 x OUT 80 (00)             ; preamble
    OUT 80 (FBh)                 ; sync
    OUT 80 ((FD78h))             ; address byte
    512 x OUT 80 (data)          ; with CALL EEDE (no-op gate) per byte
    OUT 80 (check byte)          ; c = rol(c ^ b)
    -> EE00h (next sector) ... IN 82 at EE1Bh

### Implementation

* `advantage_sys.sv`: `OUT 83` → `wrflag_set`. `OUT 80` WAITs on `~wr_ready`, and its
  falling edge (`wr_taken`) hands the byte to the sequencer. `IN 82` ends a write as well
  as a read.
* `floppy_ctrl.sv` write sequencer: `OUT 83` latches the physical sector under the head
  (`sec_idx`, the same rule reads apply at `IN 81`). `OUT 80` is a one-byte holding
  register drained every 32 µs (the manual's "waits until the controller has written the
  byte"), and it also waits while the track buffer is not ready, so a fill can never
  overwrite written bytes. The capture FSM skips the `00`s up to `FBh`, records the
  address byte (diagnostic `wr_addr_mismatch`), stores the 512 data bytes into
  `track_buf`, checks the check byte (diagnostic `wr_crc_err`), and pulses `wr_commit`.
  A sequence ending early after some data bytes still commits, since a partial write
  corrupts the sector on a real disk too.
* `track_buf.sv`: `wr_commit` marks the sector dirty, and `S_IDLE` writes it back at once
  (a flush-only path that needs no motor and does no refill). A dirty bit is cleared when
  its block is issued, so a sector rewritten during its own write-back is flushed again.
  A commit arriving in the same clock as a step counts as pending, so it is flushed to the
  old track before the refill. `sd_wr` is held until `sd_ack` rises; the block is done
  when `sd_ack` falls (the `u765` pattern). `buf_ok` stays high during a same-track
  flush.
* LEDs (current map in `readme.md`): LED5 = sector write committed, LED6 = SD
  write-back in flight (both stretched ~100 ms). LED5 without LED6 means the io
  controller is not servicing `sd_wr` for the `S0` mount.

### Verification

* `tools/lint/tb_floppy_ctrl_write.sv`: pacing, offsets/data, the sector latched at
  `OUT 83`, a single commit, partial commit on early `IN 82`, and the `buf_ok` gate. It
  fails if the 32 µs pacing is removed.
* `tools/lint/tb_track_buf_write.sv`: mock `user_io` cmd 18h. Checks single-sector
  write-back to the right LBA with the exact bytes, no refill, `buf_ok` held, commits
  during a flush not lost, flush with the motor off, and flush-old-then-refill on a step.
* `tools/boot_sim/run_write.py`: boots CP/M in the co-sim and calls `ED3Ch` directly.
  1-sector write, read-back and verify, then a 3-sector consecutive write and read-back:
  all pass, only the target sectors change, no WAIT watchdog.

## 25. "00001000 Hardware failure" on cold start: the PROM tests the parity checker

On every cold start the PROM printed `00001000  Hardware failure`; after a reset it
did not. The PROM prints the error byte `(C001h)` in binary (`8BC9h`, string at
`8CAFh`); bit 3 is set provisionally at `8876h` and cleared at `88C6h` only if port
60h bit 0 reads **0** after the RAM pass.

The pass (`887Eh..88BAh`) does `OUT 60h,02h` (bit 1 = enable checking, any write
clears the latch), then for each of the 4 RAM banks reads every byte **before**
writing it (`888Eh: ld a,(hl)`, value discarded). On a real machine at power-up
DRAM holds garbage with random parity, so those reads must latch a parity error;
seeing it proves the checker works. The test only runs on a cold start, which is
why the message disappeared after a reset. The CP/M BIOS (`FA55h`: `IN 60h; CPL;
AND (F615h)`, mask 01h) treats bit 0 = 0 as "RAM PARITY ERROR" and on error writes
`OUT 60h,00h` (checking off).

The RTL returned a constant FFh, so the checker looked dead. `advantage_sys.sv`
now keeps one "parity valid" bit per main-RAM byte (64K x 1 BRAM, zero at
configuration, kept across a warm reset, set by every CPU write). A CPU read of a
never-written byte with checking enabled latches the error; IN 6x returns
`{7'h7F, ~perr}`. Because the cold-boot pass writes all 64 KB, normal operation
never sees an error.

Co-sim (`tools/boot_sim/model.py`, `parity=True` by default): error byte at
`88EEh` is 08h without the model and 00h with it; CP/M boots, the BIOS parity
handler (`FAB7h`) is never reached.

## 26. Second drive

The controller already decoded both drive-select bits of `OUT 81` and kept a head
position per drive. Now everything else is per drive too:

* OSD `S1` mounts drive 2 (user_io slot 1). `disk_mounted` and `two_sided` are latched
  per drive when that drive's `img_mounted` pulses (img_size is valid with it).
* `floppy_ctrl`: `drv` = selected drive, `ltrk0`/`ltrk1` per drive with side folding
  per drive (`side_eff` for the address byte). The write sequencer latches the drive
  at `OUT 83` (`wr_drv`) and tags the commit (`wr_commit_drv`).
* One `track_buf` per drive, so alternating A:/B: (e.g. `PIP`) never refills a track
  just because the other drive was used. Reads and `buf_ok` come from the selected
  drive's buffer; writes and commits go to the drive latched at `OUT 83`.
* `sd_mux` shares the user_io block interface: one transfer at a time, grant
  released when the granted buffer's request has dropped and `sd_ack` has fallen.
  The waiting buffer sees no ack, no strobes and **no buffer address** (track_buf
  ends a fill block on `&sd_buff_addr`; without the gating the other drive's transfer
  completes it — `tools/lint/tb_sd_mux.sv` fails that way).
* RAM budget: each track buffer copy is sliced 1K deep (`max_depth = 1024`, 5 M9K
  instead of 8), and the 8035 ROM/RAM carry `ramstyle = "M9K"`: with the second
  buffer, synthesis otherwise silently moved them to logic (120% LEs).
  Result: 61/66 M9K, ~6.6K LEs.

Co-sim `tools/boot_sim/run_drive2.py --disk A --disk2 B`: CP/M booted from drive 1;
via `ED3Ch` with C = 82h, drive 2 reads its own image, a write changes only the
target sector of drive 2's image, read-back and verify pass, A -> B -> A switches
read correctly, no WAIT watchdog.

## 27. Side 1 of double-sided disks: track order and address byte

DEMODIAG (358400 bytes, double sided) showed its menu, but options 1, 2, 4-7 fell
back to the menu after loading; DIAGNOSTICS worked. Two side-1 bugs, present since the
beginning (only CPMBASIC, which is single sided, had been exercised):

1. **Track order.** The loader's converter (`ED72h`) maps a logical track B >= 35 to
   cylinder `69 - B` on side 1: side 1 runs backwards (logical 35 = cylinder 34). The
   `.NSI` image is in logical order, so cylinder c on side 1 is image track `69 - c`.
   The RTL used `35 + c` (correct only for c = 17). The DEMODIAG directory
   (track 0, sectors 0-1, 16-byte entries: name, logical sector, length, type)
   confirms it: PIX2 is at logical sector 596, read as cylinder 10 side 1
   sectors 6-9 then cylinder 9 side 1 sectors 0-1 = logical 59:6 .. 60:1.
   Section 1's `lba = (side*35 + trk)*10 + sec` is wrong for side 1.
2. **Address byte.** The side adds 10h (`AND 40h ... RRCA; RRCA` at `ED7Fh`); the
   RTL built `{4'b0, side, 3'b0}` (08h). Every side-1 field was rejected.

Fixed in `floppy_ctrl.sv` (`ltrk = side ? 69 - cyl : cyl`, side at bit 4).
`tb_floppy_ctrl_addr.sv` now checks cylinder 10 side 1: logical track 59, address
byte 94h. The Python model had the right address byte; its track order is fixed
too, and it now has keyboard input (`Sys.press(ps2_code)`, the matrix the 8035
scans). Rendering display RAM after each menu option showed DEMO text, BUSIGRAPH,
LINE DRAWINGS, KALEIDOSCOPE and EXPLANATIONS correctly with the fix; with the old
track order DEMO's large font (PIX2, side 1) came out as garbage.
