# Information
Hitachi Basic Master Jr (MB-6885), the Japanese home computer of 1981, with 64 KB of RAM and the MP-1710 color
adapter. Based on the Basic Master Jr core for MiSTer.

# How to run
No additional ROM file is needed. The computer starts in BASIC. `MON` goes to the monitor, and the
`E` key there returns to BASIC.

In this BASIC `NEXT` needs the name of the variable.

## Keyboard
The symbols are in the places of a US keyboard. As in the original computer, each key must be released before
pressing the next one, or the second is lost.

| Key | Basic Master Jr |
|---|---|
| Esc | BREAK |
| \ | Yen |
| Left Ctrl | Alphanumeric |
| Right Ctrl | Kana |
| Left Alt | Kana shift |

## Tapes
Choose a WAV file with `Load Tape`, of any sample rate, in 8 or 16 bits, mono or stereo (the left channel is used).
CAS files with 8-bit samples at 9600 Hz can be used too. Then load it at the original speed, 300 baud:

- Programs in BASIC (their name ends in `.S`): `LOAD` and the name.
- Programs in machine code (`.B`): `MON`, then `L` and the name.
  To run them, `G`, the start address and Space, as in `G0400 `.

The computer starts and stops the tape. A block with errors shows ERROR. Use `Rewind Tape` to go back to the start.

With `Tape Input` in Line the tape is the audio input of the board. `SAVE` sends the program to the audio output.

## OSD entries
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Audio: plays the sound of the tape while it loads.
- Scanlines: darkens alternate lines of the picture.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the tape is playing

# Changelog
- 0.1. Initial release
