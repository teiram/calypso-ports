# Information
Sharp MZ-800, sold in Europe since 1985, with 64 KB of RAM, 32 KB of video RAM (the MZ-1R25 expansion is included), the
sound chip, the tape recorder, two joysticks, the Quick Disk and two floppy drives. It also runs the programs of the MZ-700.

# How to run
No additional ROM file is needed. The computer starts with a menu: C loads a tape and M goes to the monitor.

The `Start Screen` option is the screen that programs find when they start. It is the switch at the back of the computer.
The menu, the monitor and BASIC are the same in both positions:
- MZ-700: the text screen of the MZ-700. It is needed for the programs of the MZ-700, and most of the ones for the MZ-800
  change to their own graphics.
- MZ-800: the graphics of the MZ-800, with all the colors in black. Some programs need it.

If a program shows a black screen or garbage, try the other one. Change it before loading the program.

## Tapes
Choose a MZF, M12 or MZT file with `Load Tape` and press C in the menu. Programs load at the original speed, about 1200
baud, and start by themselves. The computer starts and stops the tape. The recorder
stops by itself after the last program: use `Rewind Tape` to go back to the start. If the computer asks for PLAY, there is
no tape or it is at the end.

With `Tape Input` in Line the tape is the audio input of the board. If nothing loads, try Line Inverted. With `Tape Audio`
in On, what the computer saves can be recorded from the audio output.

## Quick Disk
The MZ-1F11 drive. Turn it on with the `Quick Disk` option, that restarts the computer. Choose a QD file with
`Mount Quick Disk`, and then `Reset` to start its first program.

These come with the core:
- `BASIC.QD`: BASIC MZ-5Z009, the one that Sharp sold with the drive for this computer, with place for programs.
  `SAVE "NAME"`, `LOAD "NAME"` and `DIR`. When it starts, it runs the program `AUTO RUN`, that defines the function keys.
- `EMPTY.QD`: a disk without programs.
- `GAMES.QD`: a menu with some games for the MZ-800. Leave the `Start Screen` in MZ-700.

`mkqd.py`, in the `quickdisk` folder of the MZ-700 core, makes disks from MZF files. Use its option `-8` for a disk with a
menu for this computer: the ones with a menu for the MZ-700 do not load their programs here.

## Floppy disks
Two MZ-1F02 drives with their interface, the MZ-1E05. Choose DSK, D88 or D77 images with `Floppy Drive 1` and `Floppy Drive 2`, and
then `Reset`: the computer starts the disk of drive 1. It runs CP/M, with 80 columns. Programs can write to the disks, but
not format them: make a copy of an image instead.

`CPM.DSK` comes with the core: P-CP/M80 V1.0A, the CP/M that Sharp sold for this computer. It starts in a menu, `Quit`
goes to the prompt. Keep a copy of it before writing.

The interface is only there when a disk has been chosen. With `Floppy Speed` in Fast the drives turn and move 8 times
faster.

## Keyboard
The letters are capitals without Shift. The symbols are in the places of a US keyboard.

| Key | MZ-800 |
|---|---|
| Enter | CR |
| Esc | BREAK, with Shift to stop programs |
| Tab | TAB |
| F6 | ALPHA |
| Left Alt, F7 | GRAPH |
| Backspace, Delete | DEL, with Shift HOME |
| Insert | INST, with Shift CLR |
| End | Pound |
| F1 to F5 | F1 to F5 |
| Caps Lock | Inverts Shift |

## OSD entries
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape.
- Start Screen: the screen that programs find when they start, MZ-700 or MZ-800.
- Quick Disk: connects the interface and the drive.
- Mount Quick Disk: chooses the disk.
- Floppy Drive 1, Floppy Drive 2: choose the floppy disks.
- Floppy Speed: Original or Fast.
- Picture: Original has the proportions of the computer. Wide is sharper, with a pixel of the monitor for each dot, but
  28% wider: it is better for 80 columns.
- Scanlines: darkens alternate lines of the picture.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motor of the recorder is running
- LED2: on while the motor of the floppy drives is running

# Changelog
- 0.3. D88 and D77 floppy images
- 0.2. Floppy drives, for CP/M. Better picture, 720x576 at 50 Hz, with two proportions.
- 0.1. Initial release
