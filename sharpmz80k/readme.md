# Information
Sharp MZ-80K and MZ-80A, with 48 KB of RAM, the tape recorder and the PCG-8000 character generator. The MZ-80C works as
the MZ-80K.

# How to run
No additional ROM file is needed. Choose the computer with `Model`. It starts in its monitor, SP-1002 in the MZ-80K and
SA-1510 in the MZ-80A. Programs and languages, also BASIC, are loaded from tape.

## Tapes
Choose a MZF, M12 or MZT file with `Load Tape` and type in the monitor `LOAD` in the MZ-80K, or `L` in the MZ-80A, and
Enter. Programs load at the original speed, about 1200 baud, and most of them start by themselves. The computer starts and
stops the tape. Use `Rewind Tape` to go back to the start.

If a program does not start by itself, type its start address in hexadecimal in the monitor, `GOTO$1200` in the MZ-80K, or
`J1200` in the MZ-80A, and Enter.

With `Tape Input` in Line the tape is the audio input of the board. If nothing loads, try Line Inverted. With `Tape Audio`
in On, what the computer saves can be recorded from the audio output.

## Picture
The MZ-80K shows noise on the screen when a program uses the video memory outside the blanking, as the original does.

## Keyboard
The letters are capitals without Shift. The symbols are in the places of a US keyboard. In the MZ-80K, Shift and a letter
gives the symbol of that key in the original keyboard.

| Key | MZ-80K | MZ-80A |
|---|---|---|
| Enter | CR | CR |
| Esc | BREAK | BREAK, with Shift |
| Left Ctrl | SML/CAP | CTRL |
| Tab, left Alt | | GRPH |
| Backspace, Delete | DEL | DEL |
| Insert | INST | INST |
| Home | HOME, with Shift CLR | HOME, with Shift CLR |
| Keypad | Graphic keys 1 to 10 | Keypad |
| F1 to F10 | Graphic keys 11 to 20 | |
| Caps Lock | Inverts Shift | Inverts Shift |

## OSD entries
- Model: MZ-80K/80C or MZ-80A. Changing it restarts the computer.
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape.
- Scanlines: darkens alternate lines of the picture.
- Screen: the color of the screen.
- PCG-8000: connects the programmable character generator.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motor of the recorder is running
- LED2: the light of the MZ-80K

# Changelog
- 0.1. Initial release
