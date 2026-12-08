# Information
Triumph-Adler alphatronic P2/P2U port (8085A, MOS monitor, 24x80 text, two 5.25" floppy
drives, 64 KB with the P2U paging).

# How to run
Place ALPHATRON.ROM (MOS), ALPHATRON.R01 (character ROM) and ALPHATRON.R02 (keyboard 8041
ROM) in the SD card root folder or the core folder. `tools/mkroms.py alphatp2.zip` builds them
from MAME's alphatp2 set:
* ALPHATRON.ROM: the three CPU board EPROMs of each ROM set, 6144 bytes each: P2 German
  (`caap_06_00_17` + `caap_05_01_12` + `caap_04_01_03`), P2 Spanish (`caap_p2_es_1` to `_3`),
  P2U German (`mos3-p2_sks_1` + `caap_05_02_12` + `caap_04_01_03`).
* ALPHATRON.R01: the character ROM of each ROM set, 2048 bytes each. The German
  `cajp_01_01_28` for P2 German and P2U. The Spanish one has not been dumped: its slot is the
  German one with Ñ ñ Ç ç ª º ~ drawn in on the codes the Spanish keyboard sends (an
  approximation of the original ROM).
* ALPHATRON.R02: `p2_keyboard_ip8041a_8278.bin` (1024 bytes), the same for every ROM set.

They can also be loaded from the OSD with `Load MOS ROM`, `Load Char ROM` and `Load Keyboard ROM`.
A 6 KB MOS and a 2 KB character ROM still work, as P2 German only.

`ROM set` in the OSD selects the MOS and character ROM pair and resets the machine. The P2U
MOS is the German P2 one with a few changes; the 64 KB paging and the double-sided drives are
there with any ROM set, and the 64K CP/M disks use them. The
keyboard maps PS/2 keys by position, so a PC keyboard of the same language matches the keycaps:
the Spanish MOS is QWERTY, and the key right of L (Ñ on a Spanish PC keyboard) gives code 5Bh,
7Bh with Shift. In the Spanish MOS, Shift gives lower case.

After reset the screen shows `RESET`, then, once the memory test is done (about 8 seconds),
the `MOS-3-...` banner, the RAM range `$1976 4010 FFEF` and the `.` prompt. For example
`D4010,401F` (with Shift for the letters) dumps memory. The Spanish MOS shows `Reset`,
`CAAP-2500-3000` and `$1976 4010 FFFF`.

## Floppy disks
`Load Floppy 1` and `Load Floppy 2` in the OSD mount raw images: 40 tracks of 16 sectors (1-16) of
256 bytes, 163840 bytes single-sided or 327680 bytes double-sided (sides interleaved per track).
`tools/disk2img.py` converts IMD, CPCEMU DSK and Extended DSK images:

    tools/disk2img.py P2BASFOK.IMD BASIC.IMG

With the BASIC system disk in drive 1, `B` (Shift+B) at the `.` prompt boots BASIC; answer the
three questions with Enter.

# Keyboard
The PC keys map by position. With the German MOS they match a German PC keyboard (Z and Y
swapped, Ü Ö Ä on `[` `;` `'`, ß on `-`, ´ on `=`, + * on `]`, # ^ on `\`). The Spanish
keyboard is QWERTY with Ñ right of L, Ç right of Ñ (`´` on a Spanish PC keyboard, whose Ç key
gives * +) and ª º right of P.
| PC key | alphatronic key |
|--------|-----------------|
| F1-F6 | F1-F6 |
| F10 | EIN (©), hardware reset while held |
| Tab | the blank key right of `` ` # `` (Spanish) / `+ *` (German) |
| Esc | ⧉ (ESC) |
| Backspace, cursor left | ← |
| Home | Pos 1 |
| Right Ctrl | C (Korrektur), position from MAME, unconfirmed |
| Left Ctrl | ® (Repeat), position from MAME, unconfirmed |
| Caps Lock | Shift lock |
| Left / right Shift | Shift |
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
- 0.1. 8085 CPU (T80 with the 8085 extensions), MOS ROM, RAM, 24x80 display, beeper,
  keyboard (the 8041 firmware on the T48 UPI-41 core), floppy controller (FD1791 on SD
  images, two drives), P2 German, P2 Spanish and P2U ROM sets.
