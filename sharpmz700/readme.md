# Information
Sharp MZ-700, the European model, with 64 KB of RAM, the tape recorder, the MZ-1X03 joysticks and the PCG-700 character
generator.

# How to run
No additional ROM file is needed. The computer starts in its monitor, 1Z-013A. Programs and languages, also BASIC, are
loaded from tape.

## Tapes
Choose a MZF, M12 or MZT file with `Load Tape` and type `L` and Enter in the monitor. Programs load at the original speed,
about 1200 baud, and most of them start by themselves. The computer starts and stops the tape. Use `Rewind Tape` to go
back to the start.

With `Tape Input` in Line the tape is the audio input of the board. If nothing loads, try Line Inverted. With `Tape Audio`
in On, what the computer saves can be recorded from the audio output.

## Quick Disk
The MZ-1F11 drive with its interface, the MZ-1E14. Turn it on with the `Quick Disk` option, that restarts the computer, and
choose a QD file with `Mount Quick Disk`. The first program of the disk starts by itself. Without a disk, or keeping M pressed
after the reset, the monitor of the interface appears, 9Z-503M: `QD` lists the disk and `QL` and the name loads a program.
It has the commands of the tape too.

A disk has up to 64 KB and is read at the original speed, 8 seconds at most. These come with the core:
- `BASIC.QD`: BASIC MZ-5Z008, the one for the Quick Disk, with place for programs. `SAVE "NAME"`, `LOAD "NAME"` and `DIR`.
  When it starts, BASIC runs the program called `AUTO RUN`. The one in this disk defines the function keys and shows some
  help. Without an `AUTO RUN`, BASIC starts with `File not found error`, that is normal.
- `TOOLS.QD`: a menu with the utilities of Sharp: `DELETE` removes files, `QDCOPY` formats and copies disks and `TRANS`
  converts files.
- `GAMES.QD`: a menu with some games.
- `EMPTY.QD`: a disk without programs.

BASIC can not delete or replace files in a Quick Disk, `DELETE` does it. Start it from `TOOLS.QD`, mount the disk with the
files with `Mount Quick Disk` and press Space. In the list, Y marks a file to delete and N leaves it. F1 loads the files
to keep, and F1 again, when it asks for the destination disk, writes the disk without the marked ones.

`quickdisk/mkqd.py` makes disks from MZF files, with a menu if wanted, extracts them, and converts the QDF files of the
emulators.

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

## OSD entries
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape.
- Scanlines: darkens alternate lines of the picture.
- Quick Disk: connects the interface and the drive.
- Mount Quick Disk: chooses the disk.
- PCG-700: connects the programmable character generator.
- Joystick: MZ-1X03 for the programs that use the joysticks of the computer, or Cursor Keys for the others, with the
  button as Space.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motor of the recorder is running

# Changelog
- 0.2. Quick Disk. More reliable memory access
- 0.1. Initial release
