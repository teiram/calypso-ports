# Information
Camputers Lynx 128 ported from [Kyp069's core](https://github.com/Kyp069/lynx128), with disks and tapes.

# Usage
A LYNX128.ROM file must be in the root folder of the SD card or in the core's folder. It has 32 KB: the three ROMs of the
Lynx 128 (8 KB each, in order) and the disk ROM (8 KB).

## Options
- Load Disk. Disk images in LDF format. They can be written
- Load Tape. Tapes in TZX format
- Play Tape and Stop Tape. Also with Page Up and Page Down. Stop goes back to the start of the tape
- Tape Sound. To hear the tape
- Scanlines
- Swap Joysticks

## Disks
Type XROM after each reset to start the disk system. Then these commands can be used, always with EXT before the name:

- EXT DIR: files in the disk
- EXT LOAD "NAME": loads a BASIC program, then RUN
- EXT MLOAD "NAME": loads a machine code program
- EXT INFO "NAME": Type=B is a BASIC program and Type=M is machine code
- EXT SAVE "NAME": saves the BASIC program
- EXT ERASE "NAME": deletes a file
- EXT FORMAT: deletes everything in the disk
- EXT BOOT: starts CP/M, with its disk

Without EXT the commands are for the tape.

## Tapes
Type TAPE 5, the speed of most of the TZX files, then LOAD "NAME", or MLOAD "NAME" for machine code, and play the tape.
The names of the files usually say what to type. The computer stops the motor when it does not need it. A real tape
player can be connected to the audio input.

Most of the games are for the Lynx 48 and 96 and do not work in the 128: the memory is different. Look for 128K in the name.

## Keys
- Scroll Lock: BREAK
- Esc: ESC
- Caps Lock: SHIFT LOCK
- F9: Reset
- Page Up: Play the tape
- Page Down: Stop the tape

## LEDs
- LED 0: off while the ROM is loading
- LED 1: reading or writing in the SD card
- LED 2: the tape is playing

# Changelog
- 0.1. Initial release
