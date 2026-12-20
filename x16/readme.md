# Information
Commander X16 port, based on the [MiSTer core](https://github.com/vinej/X16_Mister). Work in progress.

It has the 65C816 at 8 MHz, 2 MB of banked RAM, VERA (with the FX functions), the YM2151, the keyboard, the mouse, two
joysticks, the clock and the SD card.
# Usage
An X16.ROM file must be in the root folder of the SD card or in the core's folder. It is the file rom.bin of the
[ROM releases](https://github.com/X16Community/x16-rom/releases), with the name changed. Tested with R49.
## Options
- Load ROM. Starts with other ROM file
- SD Card. The image of a card, IMG or VHD, with a partition in FAT32. The X16 can write to it
- Swap Joysticks. The first joystick is the first controller
## Keys
- Ctrl + Alt + Del: reset
- Pause: STOP
- Ctrl + Alt + Pause: RESTORE
## LEDs
- LED 0: off while the ROM is loading
- LED 1: the ROM is loaded
- LED 2: the SD card is in use

# Changelog
- 0.1. Initial version
