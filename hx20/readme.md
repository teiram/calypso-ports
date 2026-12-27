# Information
Epson HX-20 (HC-20 in Japan), a portable computer of 1982 with two HD6301 CPUs, a display of 120x32 dots, a microcassette drive and
a RAM kept by a battery.

Port of the [MiSTer core](https://github.com/uiterlix/MiSTeR-HX20) by uiterlix.

# How to run
Copy `HX20.ROM` to the root of the SD card or to the folder of the core. It has the four ROMs of the main CPU, from the BASIC to the
monitor (`$8000` to `$FFFF`, 32 KB), followed by the ROM of the second CPU (4 KB) and the boot ROM of the TF-20 floppy unit (2 KB).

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

## Floppy disks
The TF-20 is a floppy unit with two drives and its own Z80 computer. To use it:
1. Choose the system disk, `TF20.IMG`, with `Floppy A`, and another disk with `Floppy B` if you want
2. Set `TF-20 Floppy Unit` to On
3. Wait 5 seconds, as the unit has to start from its disk
4. Start BASIC from the menu. It loads Disk BASIC from drive A, in some seconds

```
FILES "A:"
LOAD "B:NAME.BAS",R
SAVE "B:NAME.BAS"
FRMAT "B:"
```

`FRMAT` erases the disk of drive B and prepares it. The images have 327680 bytes: 40 tracks of 2 sides, with 16 sectors of 256 bytes.
A program can write to the disks, so keep a copy of the system disk. LED 3 is lit while there is something to write to the SD card.

The option is the power switch of the unit: turn it off and on to start it again, `Reset` only does it with the computer. Turn it
off to start BASIC without the disks.

## External display
`External Display` connects a second screen to the computer, of 32x16 or 80x24 characters. It is drawn below the LCD, that becomes
smaller.

| BASIC | Screen |
|---|---|
| `SCREEN 1,0` | Text in the external display |
| `SCREEN 0,1` | Graphics of 128x64 dots and four colours; `COLOR ,,1` changes to the other four |
| `SCREEN 0,2` | Graphics of 128x96 dots and two colours |
| `SCREEN 0,0` | Back to the LCD |

After a change of the option, the display is empty and needs a new `SCREEN`. `DU Error` means that there is no display.

## Option ROM
The computer has a socket for a ROM of 8 KB with another program, as the SkiWriter word processor. To use it:
1. Set `Memory` to `16 KB + Option ROM`. With 32 KB the socket is disconnected, as in the real computer
2. Choose the file with `Load Option ROM`. To have it from the start, copy it as `HX20.R01` to the root of the SD card or to the
   folder of the core
3. Initialize the computer (Ctrl + Shift + 2 and the date). This erases the programs in the memory
4. The program is in the menu, after BASIC

The ROM files are not included. Only the first 8 KB of a file are used.

## Options
- `Memory`: 16 KB with the option ROM, or 32 KB with the expansion unit. Initialize the computer after a change.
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
The printer and the RS-232C port.

# LEDs
- 0: on, and off while the ROM loads
- 1: SD card
- 2: the tape is running
- 3: floppy disk, writing to the SD card

# Changelog
- 0.4. Option ROM, by Shaeon (Carlos Palmero)
- 0.3. External display
- 0.2. TF-20 floppy unit. It needs the new `HX20.ROM`
- 0.1. First version
