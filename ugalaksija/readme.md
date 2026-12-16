# Information
Galaksija, the Yugoslav home computer designed by Voja Antonić in 1983. This core follows the circuit of the
original machine, where the Z80 itself draws the screen. There is another Galaksija core for Calypso, based on
Turri's port, with more memory and the AY sound chip.

8 KB of ROM (A and B) and 8 KB of RAM. The sound is the one programs make with the tape output. Programs for the
Galaksija Plus do not work.

# How to run
No additional ROM file is needed. The picture has 50 Hz, the monitor must accept it.

## Keyboard
| Key | Galaksija |
|---|---|
| [ | : |
| Shift+2 | " |
| Shift+; | + |
| Shift+[ | * |
| Left, Backspace | Left, deletes the last character |
| Esc, End | BRK |
| Home | RPT |
| Delete | DEL |
| Page Up | LST |

## Tapes
Choose a TAP or GTP file with `Load Tape`, type `OLD` and press Enter; the order does not matter. The computer loads
at its original speed, about 35 characters per second, and the screen is off meanwhile. A program of 4 KB takes
two minutes. Type `RUN` when READY appears.

The tape stops when the computer is not loading, so the next `OLD` goes on with the next program in the file. After
the last one it starts again. Files can have up to 16 KB; GTP turbo blocks are skipped.

While no file is loaded, the tape input is the audio input of the board. `SAVE` sends the program to the audio output.

## OSD entries
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Audio: plays the sound of the tape while it loads.
- Screen Color: white, green, amber or cyan.
- Break: stops the running program.
- Reset: restarts the computer.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the tape is playing

# Changelog
- 0.2. Add tape loading and sound
- 0.1. Initial release
