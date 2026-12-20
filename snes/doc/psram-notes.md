# SNES for Calypso — v1.7

SDRAM (SNESTang style) + optional PSRAM (powerpack) for ROMs above 4MB.

Port of the SNES core (gyurco/SNES_FPGA) to the Calypso board without any
add-on: ROM, WRAM, save RAM, ARAM and VRAM all live in the board SDRAM,
following SNESTang by nand2mario (Tang Nano 20K), which runs the whole SNES
from one 8MB SDRAM.

## Memory

`sdram_calypso.sv`: three-channel interleaved controller, CL2, at 4x clk_sys
(86.4 MHz SDRAM, 21.6 MHz SNES master clock), each channel with its own
bank(s):

| Channel | Bank(s) | Contents |
|---|---|---|
| 0 | 0, 1 | ROM 0-3.75MB, save RAM (128KB) at 0x3C0000, WRAM at 0x3E0000 (the CPU uses ROM and WRAM one at a time, DMA aside, as in SNESTang) |
| 1 | 2 | ARAM, and the last 256KB of a 4MB ROM (at 0x1C0000) |
| 2 | 3 | VRAM |

- The ARAM has a channel of its own: the DSP takes the data ~18 cycles after
  the address and cannot wait behind other accesses.
- A bank is opened again at the earliest 93 ns later (tRC 60 ns).
- "Delayed write" (from SNESTang): a channel 1 write waits when channel 0 is
  reading, so the FPGA never drives DQ while the SDRAM does.
- DQ output/output-enable are plain per-pin registers (packed in the I/O cells).
- Refresh in a free frame, never while a VRAM request waits.

## Top level (`snes_calypso.sv`)

- WRAM writes at the start of the strobe, repeated at the end if the data
  changed (DMA from ROM to $2180 gives the data late in the cycle).
- VRAM writes at the end of the strobe, with the address/data seen just
  before; a new VRAM request is only made once the previous one has been
  taken (a read toggle on top of a pending write used to cancel both: lost
  writes = wrong tiles).
- Save RAM load/save through the SDRAM (sector buffer `sector_buf.sv`).
- SDRAM_CLK phase: -2985 ps, measured on a Calypso at 86.4 MHz with the
  sdram-test core (window of 25 of 80 steps centred at -1 step, all channels
  at maximum load; stable at fixed phase for 999+ runs).

## PSRAM (optional, powerpack)

- The common controller `common/psram/psram.sv` (see its readme) at
  **86.4 MHz** (4x clk_sys), byte wide, behind `psram_toggle.sv` (toggle
  req/ack of `snes_psram_bus.sv`). PSRAM_CLK comes from the controller.
- Requests/results cross between `snes_psram_bus.sv` (falling edge of
  clk_sys) and `psram_toggle.sv` on rising edges of clk_psram, which
  coincide with the falling edges of clk_sys: one full clk_psram period each
  way. A read takes 21 clk_psram cycles (243 ns) from the bus request to the
  ack, 3 cycles before the clk_sys edge that takes it; the ROM above 4MB is
  in banks the SNES always accesses in 8 master clocks (370 ns).
- At start-up `psram_detect.sv` writes and reads back 16 bytes: if they come
  back right there is a PSRAM and ROM above 4MB (ExHiROM: Tales of
  Phantasia...) lives in it; otherwise the core works without it (4MB max).
- OSD "PSRAM (ROM >4MB)": Auto / Off.
- ExHiROM needs "ROM Type" ExHiROM (or a .bin file): on Auto the mapping
  comes from the file extension (.sfc LoROM, .smc HiROM, .bin ExHiROM).
- Clocks from one PLL (`pll_cal.v`): SDRAM 86.4 MHz, clk_sys 21.6 MHz, PSRAM
  86.4 MHz (c4 is no longer used). The PLL counter order is preserved
  (`snes.qsf`) because `pll_phase.sv` selects counters by number.

## LEDs (lit = 1)

| LED | Lit | Off |
|---|---|---|
| 0 | idle | ROM download or save RAM mounted |
| 1 | SDRAM ready | SDRAM initialising |
| 2 | no PSRAM | PSRAM found |
| 3 | - | ROM download to the PSRAM lost data |
| 4 | - | ROM data still going to the PSRAM (core held in reset) |

## Core timing fixes (`rtl/`)

`rtl/CPU.vhd`, `rtl/PPU.vhd`, `rtl/PPU_PKG.vhd` and `rtl/65C816/P65C816.vhd`
are copies of SNES_FPGA with the H/V IRQ and H/VBlank timing fixes by
paulb-nl (SNES_MiSTer, branch `irq`, commit fab671f): IRQ sampled on the
falling edge of the dot clock, H/V counter reset points, registered
H/VBlank flags, IRQ synchronised in the 65C816 for WAI, Mode 7 multiplier
phase. They make the Mickey Magic demo work (its raster sync routine reads
the H counter twice and jumps through a 3-entry table: the old timing was 1-3
dots short and it jumped to $0000). Remove the copies once SNES_FPGA has
these fixes.

## Limitations

- Without PSRAM, ROMs above 4MB are not supported.
- Needs SNES_FPGA at commit b7c50e5 or later (ROM_ADDR_EARLY, RAM_SIZE...).

## Credits

- SNES core: srg320, gyurco (SNES_FPGA).
- Memory scheme: nand2mario (SNESTang).
- Calypso port and PSRAM interface (psram64.sv): teiram (calypso-ports).
- H/V IRQ and blanking timing fixes: paulb-nl (SNES_MiSTer).
- This version: Shaeon (Carlos Palmero).
