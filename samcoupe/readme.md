# Information
SAM Coupé (Miles Gordon Technology, 1989) port, from the core of Shaeon (Carlos Palmero) for the MiST family
(https://github.com/rwmist-devel/SAMCoupe_MiST), based on the [core of Sorgelig](https://github.com/sorgelig/SAMCoupe_MIST).
It has:
* 256 or 512 KB of RAM, and external RAM of 1, 2 or 4 MB.
* Two floppy drives, or one and an Atom Lite hard disk interface.
* Tapes in TAP and TZX files.
* SAA1099, SID, several DACs and the Blue Alpha VoiceBox.
* MIDI output, played by the internal General MIDI synth.
* The SAMBUS clock, with the time of the board.
* Joysticks and mouse.

# How to run
Copy these files to the root of the SD card or to the folder of the core:

| File | Contents |
|------|----------|
| SAMCOUPE.ROM | The ROM of the SAM, 32 KB. Needed, included |
| SAMCOUPE.R01 | The boot ROM of the Atom Lite, 32 KB. Only needed to boot from it, included |

Mount a disk in drive 1 at the start screen and it boots by itself. If not, press F9.

# Keys

| Key | Function |
|-----|----------|
| F1 to F10 | Keys F1 to F0 of the SAM |
| Left Alt | Symbol |
| F11 | NMI button (Break) |
| Ctrl+F11 | Reset |
| Alt+F11 | Reset |
| Ctrl+Right Shift | Keyboard for Spectrum programs, on and off |
| F12 | OSD |

# OSD
* Mount Drive 1, Mount Drive 2: floppy images (MGT, IMG, SAD, DSK and EDSK).
* Mount Atom Lite: a hard disk image, raw (IMG, HDD, VHD) or HDF.
* Drive Write: Allow to save to the images, also to the one of the Atom Lite. Prohibit at the start.
* Load Tape, Tape Play/Stop, Tape Rewind.
* Hardware:
    * CPU Speed: Normal is the one of the SAM.
    * ZX Mode Speed: speed in the screen mode 1. Real is the one of a Spectrum.
    * Internal RAM: 512K or 256K.
    * External RAM: 1MB, 2MB, 4MB or Off.
    * Right Bay: Drive 2 or Atom Lite.
    * Disk Speed: Fast to load faster. Original for the programs that fail with it.
    * Tape Start: Auto, or By hand with Tape Play/Stop.
* Sound and Video:
    * SID: 6581 or 8580.
    * DAC 7C-7F: the device in those ports, Blue Alpha (sampler and VoiceBox), SAMVox or Paula.
    * Scanlines.

The changes of RAM and Right Bay need a `Reset`.

# Floppy disks
All the formats can be written. The EDSK images can not be formatted.

# Tapes
Load a TAP or TZX file (up to 3 MB) and type `LOAD ""`. The tape starts and stops by itself. After booting a disk, type `DEVICE T`
first.

# Atom Lite
1. Set Right Bay to Atom Lite.
2. Mount an image with B-DOS for the Atom Lite.
3. `Reset`. With `SAMCOUPE.R01` it boots by itself.

Without `SAMCOUPE.R01`, B-DOS has to be loaded from a floppy disk in drive 1.

# MIDI
What the programs send to the MIDI port of the SAM is played by the internal synth, mixed with the sound of the computer.
There is no MIDI input.

# LEDs
* LED 0: on, and off while a file loads.
* LED 1: drives and SD card.

# Changelog
* 0.2: new core, with tapes, Atom Lite, MIDI, clock, SID, DACs, more disk formats and external RAM sizes. Check the options
  of the OSD if they were saved with the previous version.
* 0.1: first version.
