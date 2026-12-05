# Q*bert for Calypso

## Information

Gottlieb Q*bert (1982), ported from
[Arcade-QBert_MiSTer](https://github.com/MiSTer-devel/Arcade-QBert_MiSTer).
Needs the PSRAM powerpack.

* The program ROM (40 KB) is in the powerpack PSRAM, through the common
  controller (`common/psram`); the sprite ROM (64 KB) is in the SDRAM; the
  rest stays in block RAM (all 66 M9Ks are used).
* After the ROM download the program ROM is read back from the PSRAM and
  checked against the downloaded bytes (LED 1 lights if it is wrong); the CPU
  starts when the check is done.
* The 8088 core runs at 50 MHz (it does not reach the original 100 MHz on the
  Cyclone 10 LP); its bus cycle timing is scaled so the bus still runs at
  5 MHz. ROM fetches wait for the PSRAM through the 8088 READY input.
* The board makes several clocks from logic (as the original TTL design); they
  are declared in `qbert.sdc` so the fitter times them.

## How to run

Put `QBERT.ROM` on the SD card (loaded at start, or with "Rom reload"). It is
the MiSTer MRA layout of `Q'bert (US, Set 1)` concatenated into one file of
118784 bytes:

| Offset | Files |
|---|---|
| 0x00000 | qb-bg0.bin, qb-bg1.bin |
| 0x02000 | qb-rom0.bin, qb-rom1.bin, qb-rom2.bin |
| 0x08000 | 16384 bytes of 00 |
| 0x0C000 | qb-fg0.bin, qb-fg0.bin, qb-fg1.bin, qb-fg1.bin, qb-fg2.bin, qb-fg2.bin, qb-fg3.bin, qb-fg3.bin |
| 0x1C000 | qb-snd1.bin, qb-snd2.bin |

Joystick: directions, button 1 (test switch), start 1 / 2, coin. OSD:
scanlines, blend, OSD rotation (for a monitor turned to vertical), vertical
flip, test mode, original column bug, diagonal joystick.

The picture is not rotated: like the original cabinet, the game is drawn for a
vertical monitor. Rotating it (as `mist_dual_video` does) needs a frame buffer
in the SDRAM, which here feeds the sprite ROM, and all block RAM is in use.

The io controller firmware must run its flash at sys_clk / 4
(calypso-firmware 0e240dd or later): at 125 MHz the PSRAM traffic crashes it
after a while (OSD and keys dead).

## LEDs (lit = 1)

| LED | Lit |
|---|---|
| 0 | ROM downloading |
| 1 | program ROM check failed (PSRAM contents wrong) |

## Changelog

* 0.1: First release.
