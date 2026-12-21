# Information
Mattel Aquarius port adapted from the [MiSTer version](https://github.com/MiSTer-devel/Aquarius_MISTer)

# How to run
AQUARIUS.ROM file must be provided in the SD card root folder (or core folder)

# Aquarius II
The `Model` option of the menu changes to the Aquarius II, that Radofin sold in small numbers in 1984. It is the same computer with a better keyboard and Extended BASIC, with the new commands `EDIT`, `LOCATE`, `MENU`, `CLS`, `LINE`, `CIRCLE`, `GET`, `PUT` and `DRAW`. Changing the option resets the computer.

It needs the AQUARIUS.ROM file of this version, of 12 KB: the BASIC of the Aquarius (S2) and the 4 KB of the extension. With the old file of 8 KB both models are the first one. The CP/M cartridge takes the place of the extension.

# CP/M
The Aquarius was designed to run CP/M. The document "System Description" of the computer says: "When CP/M DOS is connected to the Aquarius, the CP/M program replaces the BASIC compiler program, and the BASIC compiler program is moved to a higher memory location". The computer has a port for that, and Mattel announced the disk drive and the controller card for it ([COMPUTE!, January 1983](https://www.atarimagazines.com/compute/issue32/019_1_MATTELS_NEW_HOME_COMPUTER.php)). As far as we know, they were never sold. The expansion in this core is our own idea of what it could have been, not a copy of the original.

The `CP/M Cartridge` option of the menu adds an expansion with memory, an 80 column screen and a WD1793 disk controller with two drives, to run CP/M 2.2. Changing the option resets the computer.

- `CP/M Disk A` and `CP/M Disk B` take DSK images of 400 KB: 40 tracks, two sides, 10 sectors of 512 bytes. A disk with the system has to be in drive A to start.
- These disks come with the core, all of them start the system: `CPM.DSK` (CP/M tools, MBASIC and Zork), `WORDSTAR.DSK`, `SCALC2.DSK` (SuperCalc 2), `ZORKS.DSK` (Zork I, II and III) and `BLANK.DSK`, an empty one.
- Press Ctrl+C in the CP/M prompt after changing a disk.
- The terminal is a Heathkit H19. Choose it (or Zenith Z19) when installing programs.
- In CP/M the keyboard is a PC one with US layout. The keys repeat, and the arrows give the control codes of WordStar.
- The `Screen` option selects the 40 column screen of the computer or the 80 column one. In Auto it changes when CP/M starts.

The sources of the system are in the `cpm` folder, with `mkdisk.py` to make disks and to add or extract files.

# Changelog
- 0.6. Aquarius II. Use the new AQUARIUS.ROM file.
- 0.5. CP/M: cursor, PC keyboard with repeat, beep, more functions of the H19 terminal. WordStar and SuperCalc are set up for it. The disks of 0.4 have an error that could change the memory of big programs, use the new ones. To keep your files, copy them to a new disk with `PIP`.
- 0.4. CP/M cartridge with 80 columns and two disk drives. Programs can not write over the BASIC ROM and the cartridges.
- 0.3. The Enter key works at the first press on the splash screen. The Tape Sound option does not change the speed of the computer. More reliable memory access.
- 0.2. Reverse syncs for a more compatible video signal.
- 0.1. Initial release. Takes some effort to get enter recognized on the splash screen
