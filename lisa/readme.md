# Information
Apple Lisa port of [Apple-Lisa_MiSTer](https://github.com/MiSTer-devel/Apple-Lisa_MiSTer), the MiSTer
version of alexthecat123's [LisaFPGA](https://github.com/alexthecat123/LisaFPGA).

Lisa 2/5: 68000 at 5 MHz, up to 2 MB of RAM, 720x364 monochrome video, ProFile hard disk and the internal
Sony 400K floppy drive.

Differences with the MiSTer core:
- CPU at 1x speed only.
- Boot ROM revision H and I/O ROM A8 only (the ones for the Sony drive).
- No serial ports.

# How to run
The ROMs are built into the core.

The hard disk is a ProFile image with 532-byte blocks (`.IMG`, `.VHD`), for instance a 5 MB ProFile is
9728 x 532 = 5,175,296 bytes. Mount it with `Mount Hard Disk`.

Floppies are DiskCopy 4.2 400K images, renamed to `.DC4` (`.DSK` and `.IMG` work too), mounted with
`Mount Floppy`. They can be read and written, but must already be formatted.

The Lisa is switched on automatically after loading the core. F11 is the power button: switch the Lisa
off with F11 before loading another core, so the disks are left in order.

The Apple (Command) key is Alt.

OSD entries:
- RAM Size: 2 MB (default), 1.5 MB, 1 MB or 512 KB. The Office System needs 1 MB.
- Screen Color: paper white, green or amber.
- Scanlines.

# LEDs
- LED0: disk access
- LED1: the Lisa is on

# Changelog
- 0.1. Initial release
