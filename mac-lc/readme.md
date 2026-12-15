# Information
Macintosh LC port of [MacLC_MiSTer](https://github.com/MiSTer-devel/MacLC_MiSTer) by Dani Sarfati.

68020 at 16 MHz, 2, 4 or 6 MB of RAM, 640x480 video with up to 256 colours, sound, one SCSI hard disk and
a floppy drive.

It needs the powerpack with PSRAM, which holds the video memory.

Differences with the MiSTer core:
- 6 MB of RAM at most.
- No serial ports and no CD-ROM.
- One hard disk.
- 640x480 monitor only.

# How to run
The 512 KB Macintosh LC ROM (checksum `350EACF0`) must be provided as `MACLC.ROM` in the SD card root
folder. It can also be loaded with `Load ROM` in the OSD.

The hard disk is a raw SCSI disk image (`.HDA`, `.IMG`, `.VHD`) with a system that supports the LC, like
System 6.0.8 or 7.0.1. `MACLC.VHD` in the root folder is mounted automatically, or use `Mount SCSI Disk`.

The settings that the Mac keeps in its battery backed memory (PRAM) are saved if an image is mounted with
`Mount PRAM`: any file of 512 bytes or more, with the `.NVR` extension. They are written every 30 seconds
when they have changed, and on a reset. To have both mounted automatically, name the files `MACLC.HD0` (disk)
and `MACLC.HD1` (PRAM), and don't use `MACLC.VHD`.

Floppy disks are raw images (`.DSK`, `.IMG`) of 400K, 800K, 720K or 1.44 MB, mounted with `Mount Floppy`.
DiskCopy 4.2 images must be converted to raw images first. Each sector goes to the image as soon as the Mac
writes it. A disk can be erased, but only to the size of its image: a 720K disk can't become an 800K one. To
change the disk, drag it to the Trash first, then mount another image. A disk that wasn't ejected this way stays
on the desktop after the change, as on a real Mac.

Shut down from the `Special` menu before loading another core.

OSD entries:
- Memory: 2 MB (default), 4 MB or 6 MB of RAM. It changes with the next reset.
- Interrupt (MacsBug): the programmer's switch of the Mac.
- Clear PRAM and Reset: back to the default settings.

# LEDs
- LED0: ROM download in progress
- LED1: Hard disk, PRAM or floppy access

# Changelog
- 0.1. Initial release
- 0.2. Floppy drive (read only)
- 0.3. 400K and 800K floppy disks can be written
- 0.4. 720K and 1.44 MB floppy disks can be written
