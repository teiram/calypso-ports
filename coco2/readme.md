# Information
CoCo2/Dragon port based on the [MiST Core](https://github.com/gyurco/CoCo2-FPGA)
# How to run
A customized COCO2.ROM file must be provided in the SD card root folder (or core folder), with the following layout, based on the mame project ROMS:

- bas12.rom.     Tandy CoCo2 basic ROM (8Kb) 0000 -  1FFF
- extbas11.rom.  Extended Basic ROM (8Kb)    2000 -  3FFF
- disk11.rom.    Disk ROM (8Kb)              4000 -  5FFF
- d32.rom.       Dragon 32 ROM (16Kb)        6000 -  9FFF
- d64_1.rom      Dragon 64 ROM1 (16Kb)       A000 -  DFFF
- d64_2.rom      Dragon 64 ROM2 (16Kb)       E000 - 11FFF
- ddos10.rom     Disk OS (8Kb)              12000 - 13FFF

Disks are images without a header (DSK). In the Dragon the images of 360 KB are disks of 40 tracks and two sides. A
VDK file becomes a DSK by removing its header, usually the first 256 bytes.

# Changelog
- 0.2. Double sided disks of the Dragon. Version in the OSD. Better SDRAM timing
- 0.1. Initial release
