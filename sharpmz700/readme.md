# Information
Sharp MZ-700, European and Japanese, and MZ-1500, with 64 KB of RAM, the tape recorder, the Quick Disk, two floppy drives,
the MZ-1X03 joysticks and the PCG-700 character generator.

# How to run
No additional ROM file is needed. Choose the computer with `Model`:
- MZ-700: the European model. It starts in its monitor, 1Z-013A. Programs and languages, also BASIC, are loaded from tape.
- MZ-700 Japan: the monitor 1Z-009B, the Japanese characters and keyboard, and a picture of 60 Hz. For the Japanese
  programs.
- MZ-1500: the successor sold in Japan in 1984. It adds 1024 characters of 8 colors, a palette, two sound chips in stereo,
  and the Quick Disk inside. It runs most programs of the MZ-700 too.

The MZ-1500 starts the Quick Disk. Without a disk it shows a menu: Q for the Quick Disk, C for the tape and M for the
monitor. Its programs in BASIC need its own version, MZ-5Z001, in the disk `BASIC1500.QD`.

## Tapes
Choose a MZF, M12 or MZT file with `Load Tape` and type `L` and Enter in the monitor. Programs load at the original speed,
about 1200 baud, and most of them start by themselves. The computer starts and stops the tape. Use `Rewind Tape` to go
back to the start.

With `Tape Input` in Line the tape is the audio input of the board. If nothing loads, try Line Inverted. With `Tape Audio`
in On, what the computer saves can be recorded from the audio output.

## Quick Disk
The MZ-1F11 drive with its interface, the MZ-1E14. Turn it on with the `Quick Disk` option, that restarts the computer. The
MZ-1500 always has it. Choose a QD file with `Mount Quick Disk`. The first program of the disk starts by itself. Without a
disk, or keeping M pressed after the reset, the monitor of the interface appears, 9Z-503M: `QD` lists the disk and `QL` and
the name loads a program. It has the commands of the tape too.

A disk has up to 64 KB and is read at the original speed, 8 seconds at most. These come with the core:
- `BASIC.QD`: BASIC MZ-5Z008, the one for the Quick Disk, with place for programs. `SAVE "NAME"`, `LOAD "NAME"` and `DIR`.
  When it starts, BASIC runs the program called `AUTO RUN`. The one in this disk defines the function keys and shows some
  help. Without an `AUTO RUN`, BASIC starts with `File not found error`, that is normal.
- `BASIC1500.QD`: BASIC MZ-5Z001, the one of the MZ-1500, with the commands for the PCG, the palette and the sound chips.
- `TOOLS.QD`: a menu with the utilities of Sharp: `DELETE` removes files, `QDCOPY` formats and copies disks and `TRANS`
  converts files.
- `GAMES.QD`: a menu with some games.
- `EMPTY.QD`: a disk without programs.

BASIC can not delete or replace files in a Quick Disk, `DELETE` does it. Start it from `TOOLS.QD`, mount the disk with the
files with `Mount Quick Disk` and press Space. In the list, Y marks a file to delete and N leaves it. F1 loads the files
to keep, and F1 again, when it asks for the destination disk, writes the disk without the marked ones.

`quickdisk/mkqd.py` makes disks from MZF files, with a menu if wanted, extracts them, and converts the QDF files of the
emulators.

## Floppy disks
Two drives with their interface, the MZ-1E05, for the two models of the MZ-700. The interface is connected while there is
a disk in any of the drives. Choose a DSK, D88 or D77 file with `Floppy Drive 1` and type `F` and Enter in the monitor: the disk
starts. With the Quick Disk connected too, it starts by itself after a reset. Programs can write to the disks, but not
format them.

With `Floppy Speed` in Fast, the disks turn 8 times faster.

## Keyboard
The letters are capitals without Shift. The symbols are in the places of a US keyboard.

| Key | MZ-700 |
|---|---|
| Enter | CR |
| Esc | BREAK, with Shift to stop programs |
| Tab, F6 | ALPHA |
| Left Alt, F7 | GRAPH |
| Backspace, Delete | DEL, with Shift HOME |
| Insert | INST, with Shift CLR |
| End | Pound |
| F1 to F5 | F1 to F5 |
| Caps Lock | Inverts Shift |

The Japanese models have some differences:

| Key | MZ-700 Japan, MZ-1500 |
|---|---|
| Tab, F6 | Letters |
| Left Alt, F7 | Katakana |
| F8 | Graphics |
| Backslash | Yen |
| ~ | Down arrow |

The European programs, also `BASIC.QD`, show katakana in the place of the small letters, and some symbols are in other keys:
in the MZ-1500 use `BASIC1500.QD`.

## OSD entries
- Model: MZ-700, MZ-700 Japan or MZ-1500. The computer starts again.
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape.
- Scanlines: darkens alternate lines of the picture.
- Quick Disk: connects the interface and the drive.
- Mount Quick Disk: chooses the disk.
- Floppy Drive 1, Floppy Drive 2: choose the disks.
- Floppy Speed: the original one, or 8 times faster.
- PCG-700: connects the programmable character generator, only in the MZ-700.
- Joystick: MZ-1X03 for the programs that use the joysticks of the computer, or Cursor Keys for the others, with the
  button as Space.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motor of the recorder is running
- LED2: on while the motor of the floppy drives is running

# Changelog
- 0.4. Floppy drives in the MZ-700
- 0.3. MZ-1500 and Japanese MZ-700
- 0.2. Quick Disk. More reliable memory access
- 0.1. Initial release
