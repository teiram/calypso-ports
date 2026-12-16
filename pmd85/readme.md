# Information
Tesla PMD 85-2A, the Czechoslovak home computer of 1985, with 64 KB of RAM, ROM packs, tape and the MIF85 sound card.
Based on the PMD 85 core for MiSTer.

# How to run
No additional ROM file is needed. The computer starts in its monitor, with the message `++ Os ready ++`.

## ROM packs
BASIC and other programs come in ROM packs, RMM files of up to 64 KB. Choose one with `Load ROM Pack`, and the
computer restarts with it. `basic2A.rmm` is the BASIC-G of this model. A pack in the SD card with the name PMD85.ROM
is loaded when the core starts.

## Tapes
Choose a PTP file with `Load Tape`, or a file with the bytes of a single tape, with the extension PMD or TAP. Then load it
at the original speed, 1200 baud, with the number of the program:

- In the monitor, `MGLD00`. Programs that do not start by themselves need `JUMP` and their address, as in `JUMP 2000`.
- In BASIC, `LOAD 00`. `SAVE 00` saves the program.

The tape runs while the computer reads it, and stops between the parts of a program. If a program does not get its tape,
set `Tape Motor` to Always On. Use `Rewind Tape` to go back to the start.

With `Tape Input` in Line the tape is the audio input of the board. With `Tape Audio` in On, what the computer saves can be
recorded from the audio output.

## Keyboard
The letters are capitals without Shift. The symbols are in the places of a US keyboard.

| Key | PMD 85 |
|---|---|
| Enter | EOL |
| Keypad Enter | EOL, the left one |
| Esc | STOP |
| F1 to F11 | K0 to K10 |
| Left Alt | K11 |
| Ctrl | WRK |
| Tab | C-D |
| Backspace | DEL |
| Insert | INS |
| Page Up | RCL |
| Page Down | CLR |
| Up, Down | Start and end of the line |
| Home, End | The same keys of the computer |
| Caps Lock | Inverts Shift |

## OSD entries
- Load ROM Pack: chooses the ROM pack and restarts the computer.
- Remove ROM Pack: takes the ROM pack out and restarts the computer.
- Load Tape: chooses the tape file.
- Rewind Tape: goes back to the start of the file.
- Tape Input: the file, or the audio input of the board.
- Tape Motor: the tape runs only while the computer reads it, or always.
- Tape Audio: plays the sound of the tape.
- Video: green monitor, TV with greys, RGB, or the ColorACE adapter.
- Scanlines: darkens alternate lines of the picture.
- Sound: connects the MIF85 sound card to K2.
- Joystick: the connector where the joystick is. With K3 + K4 the first one is in K3 and the second one in K4.
- Mouse: connects a mouse to K2. It cannot be used together with the MIF85.
- Reset: restarts the computer and rewinds the tape.

# LEDs
- LED0: off while a file is being loaded
- LED1: the yellow light of the computer, on with the beeper
- LED2: the red light of the computer
- LED3: on while the tape is playing

# Changelog
- 0.1. Initial release
