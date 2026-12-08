# Information
Triumph-Adler alphatronic P1/P2/P2U port (8085A, MOS monitor, 24x80 text, two
5.25" floppy drives). Work in progress: the core is being written from scratch.

# How to run
Place ALPHATRON.ROM (MOS), ALPHATRON.R01 (character ROM) and ALPHATRON.R02 (keyboard 8041
ROM) in the SD card root folder or the core folder. Alternatively load them from the OSD:
* `F0` Load MOS ROM: the three CPU board EPROMs concatenated (6144 bytes), from ROM set #1
  `caap_06_00_17.bin` + `caap_05_01_12.bin` + `caap_04_01_03.bin`.
* `F1` Load Char ROM: `cajp_01_01_28.bin` (2048 bytes).
* `F2` Load Keyboard ROM: `p2_keyboard_ip8041a_8278.bin` (1024 bytes).

After reset the screen shows `RESET`, then, once the memory test is done (about 8 seconds),
the `MOS-3-...` banner, the RAM range `$1976 4010 FFEF` and the `.` prompt. For example
`D4010,401F` (with Shift for the letters) dumps memory.

## Floppy disks
`S0` Load Floppy 1 and `S1` Load Floppy 2 mount raw images: 40 tracks of 16 sectors (1-16) of
256 bytes, 163840 bytes single-sided or 327680 bytes double-sided (sides interleaved per track).
`tools/disk2img.py` converts IMD, CPCEMU DSK and Extended DSK images:

    tools/disk2img.py P2BASFOK.IMD BASIC.IMG

With the BASIC system disk in drive 1, `B` (Shift+B) at the `.` prompt boots BASIC; answer the
three questions with Enter.

# Keyboard
The original keyboard has a German layout; the PC keys map by position as on a German PC
keyboard (Z and Y swapped, Ü Ö Ä on `[` `;` `'`, ß on `-`, ´ on `=`, + * on `]`, # ^ on `\`).
| PC key | alphatronic key |
|--------|-----------------|
| F1-F6 | F1-F6 |
| Esc | ⧉ (ESC) |
| Backspace, cursor left | ← |
| Home | Pos 1 |
| Right Ctrl | C (Korrektur), position from MAME, unconfirmed |
| Left Ctrl | ® (Repeat), position from MAME, unconfirmed |
| Caps Lock | Shift lock |
| Num Lock | SM (typewriter mode) |
| Keypad | Keypad |

# LEDs
| LED | |
|-----|-|
| 0 | off while a ROM is downloading |
| 1 | a floppy image is mounted |
| 2 | drive 1 motor |
| 3 | drive 2 motor |

# Changelog
- 0.0. 8085 CPU (T80 with the 8085 extensions), MOS ROM, RAM, 24x80 display, beeper,
  keyboard (the 8041 firmware on the T48 UPI-41 core), floppy controller (FD1791 on SD
  images, two drives).
