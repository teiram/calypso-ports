# Information
Osborne 1 (Osborne Computer Corporation, 1981), the first commercially successful portable computer: a Z80 at 4 MHz with
64 KB of RAM, two floppy drives and CP/M 2.2.

[Core by Shaeon](https://github.com/shaeon/Osborne_MiST) (Carlos Palmero), based on the
[project of Jeremy Soller](https://github.com/jackpot51/Osborne_MiSTer). See the full credits in the original repository.

# How to run
The ROMs are included in the core. A CP/M system disk for the Osborne 1 is needed:

1. Mount it in `Drive A`.
2. Press Enter when the computer asks for the disk.

## Floppy disks
The disks are raw images with the extension IMG or DSK. Programs can write to them. The density is known by the size:

| Size | Disk |
|---|---|
| 102,400 | Single density |
| 204,800 | Double density |

IMD images have to be converted with the
[script](https://github.com/shaeon/Osborne_MiST/blob/main/tools/imd2img.py) of the original core. Many of the Osborne DSK
files found on the Internet are IMD images too: they start with the text `IMD`.

```
python3 imd2img.py disk.imd disk.img
```

## Options
- `Phosphor`: the color of the screen, green, amber or white.
- `Scanlines`.
- `SCREEN-PAC (104 col)`: the Osborne board for 80 and 104 columns.
- `Serial speed`: no use in the Calypso, the serial port is not connected.

## 80 and 104 columns
The screen shows 52 columns of a line of 128. To see more:

1. Set `SCREEN-PAC (104 col)` to On.
2. Start a CP/M disk that supports the board, like the one with the extended utilities (OS1XUTLS).
3. Run `SETUP`, choose `C` (screen size) and then the width: `D` for 52, `E` for 80 or `F` for 104 columns.
4. Go back with Enter, and save to memory (`M`) or to the disk (`A` or `B`).

## Keyboard
| Key | Osborne |
|---|---|
| F10 | RESET button of the front panel |
| Caps Lock | ALPHA LOCK |
| Backspace, Delete | Cursor left |
| F12 | OSD |

# LEDs
- 0: drive A
- 1: drive B

# Changelog
- 0.1. Initial version
