# Information
Sharp MZ-80B, with 64 KB of RAM, the two pages of graphics, the tape recorder and two disk drives.

# How to run
No additional ROM file is needed. The computer looks for a disk in drive 1 when it starts. Choose the images with `Drive 1`
and `Drive 2`, and then `Reset`. Without a disk it asks for `F`, the floppy disk, or `C`, the tape.

## Disks
DSK, D88 and D77 images. Programs can write to them.

## Tapes
Choose a MZF, M12 or MZT file with `Load Tape` and press `C`. Programs load at the original speed, 1800 baud, and the
computer starts, stops and rewinds the tape. Use `Rewind Tape` to go back to the start yourself.

With `Tape Input` in Line the tape is the audio input of the board. If nothing loads, try Line Inverted. With `Tape Audio`
in On, what the computer saves can be recorded from the audio output.

## Keyboard
The symbols are in the places of a US keyboard.

| Key | MZ-80B |
|---|---|
| Enter | CR |
| Esc | BREAK |
| Caps Lock | SFT LOCK |
| Left Alt | GRPH |
| Right Alt | RVS |
| Backspace, Delete | DEL |
| Insert | INST |
| Home | HOME, with Shift CLR |
| Keypad * | 00 |
| F1 to F10 | F1 to F10 |

## OSD entries
- Drive 1, Drive 2: choose the disk images.
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape.
- Scanlines: darkens alternate lines of the picture.
- Screen: the color of the screen.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motor of the recorder is running
- LED2: on while a disk image is read or written

# Changelog
- 0.1. Initial release
