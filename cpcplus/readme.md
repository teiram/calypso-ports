# Information
Amstrad CPC Plus port: 6128 Plus, 464 Plus and the GX4000 console. Based on the
[MiSTer core with Plus support](https://github.com/renaudguerin/Amstrad_MiSTer) of Renaud Guérin.

The classic CPC models are in the amstrad core.

# Current status
First version. Snapshots, expansion ROMs, mice, Multiface, Dandanator and PlayCity are not supported.

# How to run
Copy CPCPLUS.ROM to the SD card root folder. It is the cartridge sold with the computers, with the BASIC, the disk
system and the game Burnin' Rubber: press F1 for the BASIC or F2 for the game.

These computers have all their ROMs in the cartridge, so nothing starts without one. Any CPR file of up to 512 KB can
be loaded from the menu, or used as CPCPLUS.ROM. The cartridge of the computers is for the 6128 Plus and the 464 Plus;
the GX4000 needs game cartridges.

- Load Cartridge: CPR file. The machine starts again with it.
- Mount A:, Mount B: DSK disk images, only in the 6128 Plus.
- Load Tape: CDT file, only in the 464 Plus. Use `RUN"` in the BASIC and press a key.
- Model: 6128 Plus, 464 Plus or GX4000. It changes with a reset.
- FDC: Fast reads and writes the disks without the waits of a real drive.
- Tape Input: the CDT file, the audio input of the board or the tape player of the firmware (MCU).
- Tape Sound: hear the tape.
- Joysticks Swap, Right Shift and Keypad: as in the amstrad core.

## CP/M Plus
The CP/M Plus of the 6128 says "This program will not run in this environment" in the 6128 Plus, as it wants the BASIC
ROM of the 6128. It runs with a cartridge made from the ROMs of the 6128:
`tools/mkcpr.py AMSTRAD.ROM 6128.CPR` makes it from the file of the amstrad core.

# LEDs
- LED 0: on, and off while a file is loaded.
- LED 1: motor of the disk drives.

# Changelog
- 0.1. First version
