# Information
Sony SMC-777, a Japanese home computer of 1983 with 64 KB of RAM, a 3.5" floppy drive, 640x200 and 320x200 graphics, the color
palette board of the SMC-777C, the kanji ROM and the SN76489 sound chip.

Port of the [MiSTer core](https://github.com/MiSTer-devel/SonySMC777_MiSTer) by JasonA-dev and Alan Steremberg.

# How to run
Copy `SMC777.ROM` to the root of the SD card or to the folder of the core. It is the start-up ROM (`SMCROM.DAT`, 16 KB)
followed by the kanji ROM (`KANJIROM.DAT`, 144 KB). Without the second part everything works but the kanji.

The computer has no BASIC in ROM: it always starts from a disk.

## Floppy disks
Choose D88 or 1DD images with `Floppy Drive A` and `Floppy Drive B`, and then `Reset`: the computer starts the disk of drive A.
Programs can write to the disks, but not format them: make a copy of an image instead.

Most games start by themselves. The disks with the Sony system show a menu with their programs: move with the cursor keys and
press Enter.

With `Floppy Speed` in Fast the drives turn and move 8 times faster.

## Tapes
Choose a WAV file with `Load Tape`, start BASIC from a system disk and type `CLOAD "NAME"`, or `CLOAD ""` for the next program.
The computer starts and stops the tape, that loads at the original speed. `Rewind Tape` goes back to the start. With
`Tape Input` in Line, or without a file, the tape is the audio input of the board.

## Options
- `Joystick Port 2`: a joystick or the mouse, for SMC Paint.
- `Interlaced Text`: how to show the 525 lines mode of the CP/M for the SMC-70.
- `RESET Key`: the reset key of the computer, that keeps the memory.

## Keyboard
The symbols are in the places of a US keyboard.

| Key | SMC-777 |
|---|---|
| F1 to F5 | Function keys |
| F6, F10 | RUB OUT |
| F11 | HOME |
| End | CLR |
| Right Alt, alone | Kana |
| Scroll Lock | LF |

# LEDs
- 0: on, and off while the ROM loads
- 1: floppy disk
- 2: the tape is playing
- 3: Caps Lock
- 4: Kana

# Changelog
- 0.1. First version
