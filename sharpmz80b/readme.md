# Information
Sharp MZ-80B and MZ-2000, with 64 KB of RAM, all the pages of graphics, the tape recorder and two disk drives.

# How to run
No additional ROM file is needed. Choose the computer with `Model`. It looks for a disk in drive 1 when it starts. Choose the images with `Drive 1`
and `Drive 2`, and then `Reset`. Without a disk it asks for `F`, the floppy disk, or `C`, the tape.

## Disks
DSK, D88 and D77 images. Programs can write to them, but not format them: make a copy of an image instead.

With `Floppy Speed` in Fast, the disks turn 8 times faster.

## Tapes
Choose a MZF, M12 or MZT file with `Load Tape` and press `C`. Programs load at the original speed, 1800 baud, and the
computer starts, stops and rewinds the tape. Use `Rewind Tape` to go back to the start yourself.

With `Tape Input` in Line the tape is the audio input of the board. If nothing loads, try Line Inverted. With `Tape Audio`
in On, what the computer saves can be recorded from the audio output.

## Keyboard
The symbols are in the places of a US keyboard.

| Key | Computer |
|---|---|
| Enter | CR |
| Esc | BREAK |
| Caps Lock | SFT LOCK |
| Left Alt | GRPH |
| Right Alt | RVS in the MZ-80B, Kana in the MZ-2000 |
| Backspace, Delete | DEL |
| Insert | INST |
| Home | HOME, with Shift CLR |
| Keypad * | 00 |
| F1 to F10 | F1 to F10 |

## OSD entries
- Model: MZ-80B or MZ-2000. Changing it restarts the computer.
- Drive 1, Drive 2: choose the disk images.
- Floppy Speed: the original one, or 8 times faster.
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape.
- Scanlines: darkens alternate lines of the picture.
- Screen: Default is green in the MZ-80B, and the color monitor in the MZ-2000. The others are the monitor inside the
  computer, in that color. Some MZ-2000 programs only show their graphics in the color monitor.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motor of the recorder is running
- LED2: on while the motor of the disk drives is running

# Changelog
- 0.3. Sharper picture, with 80 columns of the same width. New floppy controller, at the original speed or faster
- 0.2. Add the MZ-2000
- 0.1. Initial release
