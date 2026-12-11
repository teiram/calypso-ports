# PSRAM explorer for Calypso

## Information

Explores the timing of the QSPI PSRAM of the Calypso powerpack
(ESP-PSRAM64H / APS6404L, 8 MB) at different clocks and settings, in the
spirit of PSRAMTest_MiSTer_ch96. For a plain pass/fail test of the common
controller (`common/psram`), use `psram-test`. Based on
`psram-test` (Manuel Teira) and on PSRAMTest_MiSTer_ch96 (Shaeon).

* The PSRAM clock changes at run time: 144, 133.3, 128, 120, 108, 100, 96,
  86.4, 80 and 72 MHz, from a VCO of 1296, 1200 or 1152 MHz (12 MHz * 108,
  100 or 96) divided by k. The PLL multiplier and dividers are rewritten
  through its scan chain (`rtl/pll_ctrl.sv`); the clock is measured and
  shown next to the requested one.
* At every clock the **read capture eye** is scanned: 64 words are written,
  then read back with the capture point moved in PLL phase steps of the
  capture clock (1/8 of the VCO period: 96.5, 104.2 or 108.5 ps) over four
  clock periods. Green = all words
  right, yellow = some wrong, red = all wrong. The capture point goes to the
  middle of the widest green window (white mark).
* Then the **test** runs continuously: the whole chip is written (4M words,
  pseudo random data, a new sequence every pass) and read back. Passes,
  wrong words (total and in the last pass), the OR of the bits that failed
  and the first error are shown.
* When a word fails, the first error (address, expected, read and pass) is
  kept.
* Access times of the current settings: CE# low time and cycle (with the
  CE# high gap) of a write and of a read, the resulting MB/s, and when the
  first read word is captured, counted from CE# going low.
* PSRAM_CLK is a third PLL output 1.54 ns after the PSRAM clock, inverted:
  the chip samples SIO half a period plus 1.54 ns after the FPGA drives it,
  at any clock. Writes are checked by the timing analyzer up to 144 MHz;
  reads are what the eye shows.
* In the read wait cycles SIO is driven to 0000 and released one cycle
  before the data (OSD option). On the powerpack a floating bus there gives
  data dependent read errors from 86 to 117 MHz (the first nibble comes one
  clock early or late), and 1111 makes every read fail: the chip reads SIO
  in those cycles. The original psram-test pattern did not show it because
  its first nibble was always 5.

The eye position in ns is measured from the clock edge that makes PSRAM_CLK
fall (when the chip starts driving a nibble) to the capture, so it includes
the FPGA output and input delays, the board and the chip access time.

## How to run

Load the core. The PLL is programmed and the eye scanned after ~2.7 s (right
after loading the core the io controller is busy on SPI and the scan comes
out with errors everywhere), then the test starts (about 1 s per pass at
108 MHz). A change of clock, CLK low or bus mode
programs the PLL again and repeats the eye scan.

Keys and joystick: up/down change the clock, left/right move the capture
point by one phase step from the middle of the eye, R (keyboard) scans the
eye again.

OSD:

* Clock up / down / 108 MHz.
* CE# high: clocks between operations (3, 2, 1, 4, 6, 8, 16, 32). The chip
  needs 18 ns (tCPH): 3 clocks up to 166 MHz. 1 clock is out of spec and
  fails after some passes on the powerpack.
* Burst: words per operation (1, 4, 16; bursts never cross a 1 KB page).
* CLK low: PSRAM_CLK low time from 50%, in VCO periods (0.77-0.87 ns;
  the chip asks for 45-55%; for experiments).
* Bus in read wait: drive 0 (default), float or drive 1.
* VGA pins: `Toggling` switches all the colour pins on every pixel, which disturbs the
  PSRAM like the dithered grey of a desktop does. It is on during the eye scan, and on
  alternate frames during the test (the screen flickers). Recalibrate after a change.
* Capture later / earlier / at eye middle.
* Recalibrate (scan the eye again), Restart test.

## LEDs (lit = 1)

| LED | Lit |
|---|---|
| 0 | test running |
| 1 | errors (blinks) |
| 2 | no eye found, or the PLL could not be reprogrammed |
| 3-7 | off |

## Simulation

```
iverilog -g2012 -o /tmp/mt -s tb_mt sim/tb_mt.sv sim/psram_model.v rtl/psram_qpi.sv rtl/psram_tester.sv && vvp -n /tmp/mt
```

`-P tb_mt.K=8` (clock divider), `-P tb_mt.GAP=1`, `-P tb_mt.BL=16`,
`-P tb_mt.CHANGE=1` (capture offset and recalibration), `-P tb_mt.INJ=1`
(a corrupted word), `-P tb_mt.PDRV=0..2` (bus in
the wait cycles; contention is counted). `sim/tb_screen.sv` renders a frame
to `sim/frame.ppm` (`iverilog -I rtl`). `tools/gen_rom.py` generates the screen
and font ROMs (`--preview` writes `tools/preview.png`).

## Changelog

* 0.1: First release: run-time clock 72-144 MHz, read window scan, CE# high,
  burst, CLK low and read-wait bus options, random-data whole-chip test with
  first error and access times.
* 0.2: VGA pin noise option.
