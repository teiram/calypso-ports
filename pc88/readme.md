# Information
NEC PC-8801 port of [PC88_MiSTer](https://github.com/MiSTer-devel/PC88_MiSTer), the MiSTer version of the
PC-8801 core by Puu.

PC-8801mkII SR with YM2203 sound, two floppy drives, cassette, kanji ROM, mouse and two joysticks.

Differences with the MiSTer core:
- One YM2203 only: no Sound Board II and no ADPCM.
- 31 kHz video only.

# How to run
The ROM file must be provided as `PC8801.ROM` in the SD card root folder. It can also be loaded with
`Load ROM` in the OSD. It has 393216 bytes. While there is no ROM the screen stays black and LED3 is on.

## Floppy disks
Disks are `.D88` images. Mount the image and choose `Reset` to start from it. Many games need a certain
`Mode`, often written in the name of the image (V1, V2).

Changes are kept in memory until `Save changes to Disk 1` or `Save changes to Disk 2` is chosen: do it
before switching off or loading another core.

Without a disk, BASIC starts after a few seconds and asks `How many files(0-15)?`. Press Enter to go on.
`Disk boot: Disable` avoids the wait.

## Tapes
Mount a `.T88` or `.CMT` image. It plays while the program runs the motor.

## Keyboard
The keys keep their position in the Japanese keyboard, so some symbols are on other keys:

| Key | PC-8801 |
|---|---|
| Shift+2 | " |
| Shift+8, 9 | ( ) |
| ' | : |
| Shift+' | * |
| Shift+; | + |

## OSD entries
- Mode: N88-BASIC V2, V1H (high speed), V1S (standard) or N (N-BASIC, PC-8001). Choose `Reset` after
  changing it.
- Speed: 4 or 8 MHz.
- Basic mode: BASIC or terminal.
- Cols, Lines: the text screen at start-up.
- Disk boot: `Disable` starts BASIC even with a disk in the drive.
- Input: joystick or mouse.

# LEDs
- LED0: off while the ROM is being loaded
- LED1: floppy disk access
- LED2: tape running
- LED3: there is no ROM file

# Changelog
- 0.1. Initial release
- 0.2. Fixed the black screen when the core is started from the menu
