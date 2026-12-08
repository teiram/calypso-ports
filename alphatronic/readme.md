# Information
Triumph-Adler alphatronic P1/P2/P2U port (8085A, MOS monitor, 24x80 text, two
5.25" floppy drives). Work in progress: the core is being written from scratch.

# How to run
Place ALPHATRON.ROM (MOS) and ALPHATRON.R01 (character ROM) in the SD card root folder or
the core folder. Alternatively load them from the OSD:
* `F0` Load MOS ROM: the three CPU board EPROMs concatenated (6144 bytes), from ROM set #1
  `caap_06_00_17.bin` + `caap_05_01_12.bin` + `caap_04_01_03.bin`.
* `F1` Load Char ROM: `cajp_01_01_28.bin` (2048 bytes).

After reset the screen shows `RESET`, then, once the memory test is done (about 8 seconds),
the `MOS-3-...` banner, the RAM range `$1976 4010 FFEF` and the `.` prompt.
The keyboard and the floppy drives are not there yet.

# LEDs
| LED | |
|-----|-|
| 0 | off while a ROM is downloading |

# Changelog
- 0.0. 8085 CPU (T80 with the 8085 extensions), MOS ROM, RAM, 24x80 display, beeper.
