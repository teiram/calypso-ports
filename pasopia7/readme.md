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

# RAM PAC
The BASIC saves the programs in the RAM PAC with `SAVE "NAME"`, and `LOAD "NAME"` and `FILES` read
them. It is lost when the power goes off.

# Tape
The computer reads a tape recorder connected to the audio input.

# LEDs
* LED 0: on, and off while the ROMs load.
* LED 1: motor of the tape.

# Changelog
* 0.1: first version. Tape images, floppy disks and files for the RAM PACs are not supported yet.
