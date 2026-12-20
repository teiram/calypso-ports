# Information
Commodore 128 port based on the [MiSTer core](https://github.com/MiSTer-devel/C128_MiSTer).

The C128, C64 and CP/M modes work, with 40 or 80 columns, two disk drives and two joysticks.
# Usage
A C128.ROM file must be in the root folder of the SD card or in the core's folder. It has 72 KB, with these ROMs in
this order:

- C64 BASIC (8 KB)
- C64 KERNAL (8 KB)
- C128 editor, Z80 BIOS and C128 KERNAL (16 KB)
- C128 BASIC (32 KB)
- Characters, C64 and C128 (8 KB)

It is the same file as boot0.rom of the MiSTer core.
## Options
- Disk 8 and Disk 9. The images in the drives
- Force C64 Mode. Starts as a C64
- Video Output. The screen with 40 or 80 columns. It is also the 40/80 DISPLAY key, that the computer reads when it
  starts: use Reset after changing it
- Swap Joysticks. The first joystick is in port 1. Many games want it in port 2
## Disks
The io controller is the disk drive. It needs the firmware 0.27 or newer, the disks do not work with the older ones.

With the firmware 0.28 or newer it is a fast drive, like the 1571 and the 1581. LOAD is about 10 times faster in the C128
mode, and CP/M uses it too. The C64 mode has the normal speed.

D64, D71 and D81 images can be used, in any of the two drives. With the firmware 0.28 or newer they can be written too:
saving, the disk commands of BASIC (SCRATCH, RENAME, COPY, HEADER, COLLECT...) and CP/M. Relative files can only be read.

Wait until the light of the drive goes off before switching off or changing the card.

The directory, loading programs, reading files and the direct access commands that CP/M uses work. There is no 1541
processor, so programs with their own fast loader or with copy protection do not load.

CP/M starts by itself after a Reset with its disk in drive 8. From BASIC, use BOOT.
Only with the disks that have the system (CPM+.SYS and CCP.COM), the others are for drive 9 or to change the disk when
CP/M is running. The D81 disks of CP/M need the firmware 0.29 or newer to start, with the older ones they go to BASIC.
## Keys
- End: RUN/STOP
- F11: RESTORE
- F9: ↑
- F10: =
- Esc: ESC
- Windows: Commodore
- Keypad *: HELP
- Pause: NO SCROLL
- Page Down: LINE FEED
- Caps Lock: CAPS LOCK
- AltGr + F1 to F8: ESC, ALT, TAB, CAPS LOCK, HELP, LINE FEED, 40/80 DISPLAY, NO SCROLL
- AltGr + cursor keys: the cursor keys of the top row. In CP/M it is the other way around
- AltGr + Shift: SHIFT LOCK
## LEDs
- LED 0: off while a file is loading
- LED 4: the ROM is loaded
- LED 6: C128 mode
- LED 7: the Z80 is running

# Changelog
- 0.3. Fast typing does not lose the numbers from 6 to 0, and the underline cursor is visible with 80 columns
- 0.2. Fast serial bus, burst mode and writing to the disks, with the firmware 0.28
- 0.1. Initial release
