# Information
Epson HX-20 (HC-20 in Japan), a portable computer of 1982 with two HD6301 CPUs, a display of 120x32 dots, a microcassette drive and
a RAM kept by a battery.

Port of the [MiSTer core](https://github.com/uiterlix/MiSTeR-HX20) by uiterlix.

# How to run
Copy `HX20.ROM` to the root of the SD card or to the folder of the core. It has the four ROMs of the main CPU, from the BASIC to the
monitor (`$8000` to `$FFFF`, 32 KB), followed by the ROM of the second CPU (4 KB).

The first time, the computer has to be initialized:
1. Press Ctrl + Shift + 2 (CTRL and @)
2. Type the date and time as MMDDYYHHMMSS, and press Enter
3. After some seconds the menu is complete: 1 for the monitor and 2 for BASIC

`Reset` keeps the memory.

## Battery RAM
The memory can be kept in a file when the board is off. Copy `BLANK.VHD` as `HX20.VHD` to the root of the SD card or to the folder of
the core, and it is used from the start. Other files can be chosen with `Battery RAM`. The changes are saved every 5 seconds, and when
the OSD opens, but not while a tape is running.

## Tapes
Choose a WAV file (PCM, 8 or 16 bits, up to 48 kHz) with `Load Tape`. `Tape Unit` is the drive where it is:
- `CAS1 External`: the external cassette. Type `LOAD "CAS1:"`, or `LOAD "CAS1:NAME",R` to run it too.
- `CAS0 Internal`: the microcassette drive of the computer. Type `LOAD "CAS0:"`. `WIND` rewinds it.

The computer starts and stops the tape. Its position and length are below the display: green when it is running and red when it is
recording. `Rewind Tape`, `Tape Back 10 s` and `Tape Forward 10 s` move the tape of the external cassette.

`SAVE "CAS1:NAME"` records over the file at the current position. The file does not grow: use a blank tape, as the one in
`BLANK.WAV.zip` (10 minutes, unzip it first).

With `Tape Input` in Line, the external cassette is the audio input of the board.

## Options
- `Memory`: 16 KB, or 32 KB with the expansion unit. Initialize the computer after a change.
- `Country`: the switches of the computer for the characters of each country.

## Keyboard
The symbols are in the places of a US keyboard. Letters are capitals, and small with Shift.

| Key | HX-20 |
|---|---|
| F1 to F5 | PF1 to PF5 |
| F6 | PAUSE |
| F7 | MENU |
| F8, Esc | BREAK |
| Backspace, Del | DEL |
| Ins | INS |
| Home | HOME, and CLR with Shift |
| Page Up | SCRN |
| Num Lock | NUM |
| Alt | GRPH |

# Not supported
The printer, the RS-232C port, the external display and the TF-20 floppy unit.

# LEDs
- 0: on, and off while the ROM loads
- 1: SD card, for the tape and the battery RAM
- 2: the tape is running

# Changelog
- 0.1. First version
