# Information
Tandy Color Computer 3 port based on the [MiSTer core](https://github.com/MiSTer-devel/CoCo3_MiSTer)

# How to run
The COCO3.ROM file (40Kb, included in the release) must be provided in the SD card root folder (or core folder). It is built from the MAME project ROMs:

- coco3.rom.   CoCo3 Extended Color BASIC 2.0 (32Kb)   0000 - 7FFF
- disk11.rom.  Disk Extended Color BASIC 1.1 (8Kb)     8000 - 9FFF

To build it again, `tools/mkrom.py <folder with the ROMs> [COCO3.ROM]` checks both files and writes COCO3.ROM. On a Linux shell this does the same:

    cat coco3.rom disk11.rom > COCO3.ROM

The disk ROM is used in Multi-Pak slot 2 (CoCo SDC) and slot 4 (floppy controller); the machine starts in DISK EXTENDED COLOR BASIC 2.1.

OSD entries:
- SDC Drive 0/1: .DSK or .VHD images for the CoCo SDC (Multi-Pak slot 2).
- Floppy Drive 0/1: .DSK images for the floppy controller (Multi-Pak slot 4).
- Multi-Pak: the active slot. Changing it resets the machine.
- Load Cartridge: .CCC cartridge images (Multi-Pak slot 3).
- Load Cassette: .CAS images, played with CLOADM / CLOAD. Saving to tape is not supported.
- Video, System and Controls pages: scanlines, artifact colours, turbo speed, memory size (512K, 1M, 2M), auto run, CoCo font, joysticks and mouse.

# LEDs
- LED0: ROM, cartridge or cassette download in progress
- LED1: a disk image is mounted
- LED2: SD card access

# Changelog
- 0.1. Initial release
