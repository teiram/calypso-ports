# Information
Toshiba Pasopia 7 (1983) port, from the MiSTer core of Alan Steremberg
(https://github.com/MiSTer-devel/Pasopia7_MiSTer). It has three models:
* Pasopia 7: Z80 at 4 MHz, 64 KB, 640x200 graphics in 8 colors, two SN76489 and T-BASIC7.
* Pasopia 7 LCD: the same computer with a panel of 320x64 dots.
* Pasopia: the first model (1981), with T-BASIC 1.1.

# How to run
Copy these files to the root of the SD card or to the folder of the core:
* PASOPIA7.ROM: the BIOS, the BASIC and the font of the Pasopia 7. Needed.
* PASOPIA7.R01: the ROMs of the first Pasopia, for that model.
* PASOPIA7.R02: the ROM of the Kanji PAC. Optional.

`tools/mkroms.py pasopia7.zip pasopia.zip` makes the three files from the ROM sets of MAME.

Without disks, the computer looks for them for some seconds before it asks how many drives and files
to use: answer `0` and Enter to both. The BASIC is ready when it shows `Ok`.

# OSD
* Floppy Drive 1, Floppy Drive 2, RAM PAC, Tape: choose the files.
* Rewind Tape: goes back to the start.
* Tape Speed: Fast, 3 times the original, or Normal.
* Tape Shaper: makes the signal of a bad recording clean again.
* Model: the computer starts again with the other model.
* Keyboard Symbols: US writes the symbols of an US keyboard, Japanese follows the position of the keys.
* Tape Audio: to hear the tape while the motor is on.
* Display: color monitor, or a white, green or amber one.
* Scanlines.

# Keyboard
| PC key | Pasopia key |
|--------|-------------|
| F1-F10 | F1-F10 |
| F11 | LABEL |
| Scroll Lock | KANJI |
| Left Alt | GRAPH |
| Right Alt | KANA |
| Home | HOME/CLS |
| Insert | INS |
| Backspace | DEL |

# Tapes
Choose a CAS or WAV file with `Tape`. For most of them type `CLOAD` and Enter, and `RUN` when the computer shows `Ok`.
For a program in machine code, `BLOAD#-1,"NAME"`. The computer starts and stops the tape, that also stops when no
program reads it. `Rewind Tape` goes back to the start, and choosing the file again too.

With `Tape Speed` in Fast, the computer and the tape go 3 times faster while the tape moves. The big WAV files, over
50 KB for each second, go at the normal speed. If a WAV gives errors, try it in Normal, and then with `Tape Shaper` in On.

Without a file, the computer reads a tape recorder connected to the audio input. It does not save to tape.

# Floppy disks
Choose D88 images with `Floppy Drive 1` and `Floppy Drive 2`, and then `Reset`: the computer starts the disk of drive 1.
Programs can write to them. The first Pasopia takes some 9 seconds to start a disk.

Tapes and disks are for one of the two models: a program of the other one can load and show a black screen.

# RAM PAC
The BASIC saves the programs in the RAM PAC with `SAVE "NAME"`, and `LOAD "NAME"` and `FILES` read them. Choose a file of
32 KB with `RAM PAC` to keep them in the SD card, as `RAMPAC.BIN`, that is empty. Without a file they are lost when the
power goes off.

# LEDs
* LED 0: on, and off while the ROMs load.
* LED 1: motor of the tape.
* LED 2: motor of the floppy drives.
* LED 3: the SD card was late for the tape. Rewind it and use the normal speed.

# Changelog
* 0.2: tapes in CAS and WAV files, floppy disks and a file for the RAM PAC.
* 0.1: first version.
