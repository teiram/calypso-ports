# Information
The Sage II (Sage Computer Technology, Reno, 1982) is a small computer with a 68000, sold mostly for the UCSD p-System, that also ran
CP/M-68K. It has no screen nor keyboard: it was used with a serial terminal, which is included in this core.

- 68000 at 8 MHz without wait states, with 128 KB to 1 MB of RAM.
- Two 5.25" floppy drives of 640 KB.
- TeleVideo 950, VT52 / Heath H19 or ANSI terminal of 80x24, with a status line.

Port of the [MiST core](https://github.com/rwmist-devel/SageII_MiST) by Shaeon (Carlos Palmero).

# How to run
Copy `SAGE2.ROM` to the root of the SD card or to the folder of the core. The screen stays black without it.

Choose a system disk with `Drive 0` and use `Reset`. The computer tests its memory, that takes some seconds, and starts from the disk.
Without a disk it asks for one: choose it and press a key, or `Q` for the debugger of the ROM.

There are system disks in the files of the
[SIMH simulator](https://github.com/open-simh/simh/tree/master/SAGE/FILES): `cpm68k12.imd` is CP/M-68K 1.2 and `system.imd` the UCSD p-System IV.13.

## Floppy disks
The disks are DSK images without a header. Programs can write to them and format them. The format is known by the size:

| Size | Cylinders, sides, sectors |
|---|---|
| 655,360 | 80, 2, 8. The usual one |
| 737,280 and 819,200 | 80, 2, 9 or 10 |
| 327,680, 368,640 and 409,600 | 40, 2, 8, 9 or 10 |
| 163,840, 184,320 and 204,800 | 40, 1, 8, 9 or 10 |

For an empty disk, make a file of 655,360 bytes and format it.

IMD and TD0 images have to be converted with another
[script](https://github.com/rwmist-devel/SageII_MiST/blob/main/tools/disk2dsk.py) of the original core:

```
python3 disk2dsk.py disk.imd
```

## Options
- `Drive Speed`: Fast does not wait for the disk to turn.
- `Write Protect`: for one drive or both.
- `Memory`: 512 KB, 256 KB, 128 KB or 1 MB. Some programs need more than 128 KB, the p-System IV.13 among them.
- `CPU`: 8 MHz or 14 MHz.
- `Start`: from the floppy disk, or in the debugger of the ROM.
- `Drives`: 96 TPI (80 cylinders) or 48 TPI (40 cylinders).
- `Terminal`: it has to be the one that the programs are set up for. The CP/M-68K 1.2 disk uses the TeleVideo 950, that is also good for
  the 925, 920, 912, ADM-3A and SOROC.
- `Terminal Speed`: from 19200 to 300 baud.
- `Monitor`: the color of the screen.
- `Keyboard`: US or Spanish.

A change in `Memory`, `Start`, `Drives` or `Terminal Speed` starts the computer again.

## Keyboard
| Key | Terminal |
|---|---|
| Cursor keys, Home, F1 to F10 | the codes of the chosen terminal |
| Insert | insert a character |
| Delete | DEL |
| Shift and Delete | delete a character |
| Shift and Tab | back tab |
| End | LINE FEED |

# LEDs
- 0: on, and off while the ROM loads
- 1: floppy disk

# Changelog
- 0.1. First version
