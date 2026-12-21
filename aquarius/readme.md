# Information
Mattel Aquarius port adapted from the [MiSTer version](https://github.com/MiSTer-devel/Aquarius_MISTer)

# How to run
AQUARIUS.ROM file must be provided in the SD card root folder (or core folder)

# CP/M
The `CP/M Cartridge` option of the menu adds an expansion with memory, an 80 column screen and a WD1793 disk controller with two drives, to run CP/M 2.2. Changing the option resets the computer.

- `CP/M Disk A` and `CP/M Disk B` take DSK images of 400 KB: 40 tracks, two sides, 10 sectors of 512 bytes. A disk with the system has to be in drive A to start.
- These disks come with the core, all of them start the system: `CPM.DSK` (CP/M tools, MBASIC and Zork), `WORDSTAR.DSK`, `SCALC2.DSK` (SuperCalc 2), `ZORKS.DSK` (Zork I, II and III) and `BLANK.DSK`, an empty one.
- Press Ctrl+C in the CP/M prompt after changing a disk.
- The terminal is a Heathkit H19. Choose it (or Zenith Z19) when installing programs.
- The `Screen` option selects the 40 column screen of the computer or the 80 column one. In Auto it changes when CP/M starts.

The sources of the system are in the `cpm` folder, with `mkdisk.py` to make disks and to add or extract files.

# Changelog
- 0.4. CP/M cartridge with 80 columns and two disk drives. Programs can not write over the BASIC ROM and the cartridges.
- 0.3. The Enter key works at the first press on the splash screen. The Tape Sound option does not change the speed of the computer. More reliable memory access.
- 0.2. Reverse syncs for a more compatible video signal.
- 0.1. Initial release. Takes some effort to get enter recognized on the splash screen
