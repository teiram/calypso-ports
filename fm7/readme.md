# Information
Fujitsu FM-7 and FM-8 port of [FM-7_MiSTer](https://github.com/MiSTer-devel/FM-7_MiSTer) by Alan
Steremberg, based on the FM-7 core by pcornier.

Two 6809 CPUs, 64 KB of RAM, 640x200 with 8 colours, PSG sound, two floppy drives, cassette, kanji ROM and
two joysticks. The Spanish FM-7 made by Secoinsa is included as a system ROM option.

Differences with the MiSTer core:
- No FM77AV.
- Fast tape loading is 2x.
- No relay sound and no tape progress bar.

# How to run
The ROM file must be provided as `FM7.ROM` in the SD card root folder. It can also be loaded with `Load ROM`
in the OSD. It is made by joining the two ROM files in the `releases` folder of FM-7_MiSTer, `boot1.rom`
(system ROMs) and `boot.rom` (kanji), in this order:

- Linux, macOS: `cat boot1.rom boot.rom > FM7.ROM`
- Windows: `copy /b boot1.rom+boot.rom FM7.ROM`

The result has 327680 bytes. Without it the screen stays black and LED3 is on.

## Floppy disks
Disks are `.D77` or `.D88` images of 2D disks (320 KB). Mount the image and choose `Reset`: most disks start
by themselves. Changes are written to the image.

The BASIC in ROM has no disk commands: `FILES "0:"` gives `Illegal Function Call`. To use disks from BASIC,
start the machine with an F-BASIC system disk in drive 1. Then `FILES "0:"` shows the contents of disk 1 and
`FILES "1:"` those of disk 2, `RUN"NAME"` starts a BASIC program and `LOADM"NAME",,R` a machine code one.

Some images hold several disks. `Disk 1 image` and `Disk 2 image` choose which one is in the drive.

## Tapes
Load a `.T77` image and type `RUN""`, or `LOADM"",,R` for machine code. If a tape fails to load, set
`Tape speed` to `Normal`, choose `Tape Rewind` and try again.

## Keyboard
The keys keep their position in the Japanese keyboard, so some symbols are on other keys:

| Key | FM-7 |
|---|---|
| Shift+2 | " |
| Shift+7, 8, 9 | ' ( ) |
| [ | @ |
| ] | [ |
| ' | : |
| Left Alt | GRAPH |
| Right Alt | KANA |
| Right Ctrl | BREAK |
| Caps Lock | CAP |
| F1 to F10 | PF1 to PF10 |

## OSD entries
- Machine: FM-7 or FM-8. It resets the machine.
- System ROM (FM-7): Japanese or Spanish. It resets the machine.
- Boot ROM: `Disk` for BASIC and most disks, `DOS` for OS-9.
- Tape speed: `Fast` (FM-7 only) or `Normal`.
- Tape Audio: hear the tape while it loads.
- Joystick as keys: the first joystick works as the numeric keypad, with 5 when it is released, for games
  without joystick support. The buttons are RETURN and SPACE.

# LEDs
- LED0: off while a ROM or tape is being loaded
- LED1: floppy disk access
- LED2: tape running
- LED3: there is no ROM file

# Changelog
- 0.1. Initial release
