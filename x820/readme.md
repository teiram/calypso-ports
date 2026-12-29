# Information
Three CP/M computers on a single board with a Z80, 64 KB of RAM and a text screen of 80x24:

- Big Board (1980), by Jim Ferguson, sold as a kit.
- Xerox 820 (1981), based on the Big Board.
- Xerox 820-II (1983), at 4 MHz, with double density disks and inverse, half intensity and graphic characters.

Port of the [MiST core](https://github.com/rwmist-devel/Xerox820_MiST) by Shaeon (Carlos Palmero).
The original authors of the work it is based on are mentioned in the upstream source files.

# How to run
Copy `X820.ROM` to the root of the SD card or to the folder of the core. The file has the ROMs of the three computers. The
screen stays black without it.

Choose the computer with `Computer` and a system disk with `Drive A`, and type:

| Computer | To start CP/M |
|---|---|
| Xerox 820 | `A` and Enter |
| Xerox 820-II | `L` and Enter |
| Big Board | Enter (the screen is empty until then), `B` and Enter |

The Xerox 820-II needs its own system disks. The Big Board also starts the ones of the Xerox 820.

## Floppy disks
The disks are DSK images without a header. Programs can write to them and format them, always with the format that the image
already has. The format is known by the size:

| Size | Disk | 820 and Big Board | 820-II |
|---|---|---|---|
| 256,256 | 8", one side, single density | yes | yes |
| 512,512 | 8", two sides, single density | yes | yes |
| 509,184 | 8", one side, double density | no | yes |
| 1,018,368 | 8", two sides, double density | no | yes |
| 92,160 | 5.25", one side, single density | yes | yes |
| 184,320 | 5.25", two sides, single density | yes | yes |
| 172,032 | 5.25", one side, double density | no | yes |
| 346,112 | 5.25", two sides, double density | no | yes |

IMD and TD0 images have to be converted with another
[script](https://github.com/rwmist-devel/Xerox820_MiST/blob/main/tools/disk2dsk.py) of the original core:

```
python3 disk2dsk.py disk.imd
```

The computer starts again when a 5.25" disk replaces an 8" one in drive A, or the other way round.

## Options
- `Drive Speed`: with Fast the drives turn and move 8 times faster.
- `Write Protect`: for both drives.
- `820 Monitor`: the ROM of the Xerox 820. The one of Xerox, or SmartROM 2.3 and Plus2 0.2a by MICROCode. Plus2 needs its own
  system disk.
- `Monitor`: the color of the screen.
- `Keyboard`: US or Spanish.
- `Sync Phase`: with Half Dot the text is sharper in some scalers and converters. Only for VGA monitors.

## Keyboard
| Key | Xerox |
|---|---|
| F1 | HELP |
| End | LINE FEED |
| Delete | DEL |

In the 820-II, Control-F1 prints the screen and Control-Esc goes back to the monitor.

# LEDs
- 0: on, and off while the ROM loads
- 1: floppy disk

# Changelog
- 0.1. First version
