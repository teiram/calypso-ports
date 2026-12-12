# Information
Apple IIgs port of [Apple-IIgs_MiSTer](https://github.com/MiSTer-devel/Apple-IIgs_MiSTer).

65C816 at the standard 2.8 MHz, 4 MB of RAM, all the Apple II and Super Hi-Res video modes, Ensoniq
sound, ADB keyboard and mouse, a 3.5" and a 5.25" floppy drive, and two ProDOS hard disks.

It needs the powerpack with PSRAM, which holds the 128 KB of slow RAM (banks $E0 and $E1) and the 64 KB
of sound RAM.

Differences with the MiSTer core:
- One 3.5" drive (slot 5) and one 5.25" drive (slot 6), WOZ images only.
- No accelerator (ZipGS, TransWarp GS), no Uthernet II, no serial ports.
- 4 MB of RAM.
- The clock starts at 1904 on each power-up, and the battery RAM (Control Panel settings) isn't saved.

# How to run
ROM 3 (256 KB) must be provided as `APPLE2GS.ROM` in the SD card root folder. It's the MiSTer core's
`boot.rom`: the files `341-0728` and `341-0748` of MAME's `apple2gs.zip`, with the two 64 KB halves of
`341-0748` swapped:

    cat 341-0728 > APPLE2GS.ROM
    dd if=341-0748 bs=65536 skip=1 count=1 >> APPLE2GS.ROM
    dd if=341-0748 bs=65536 count=1 >> APPLE2GS.ROM

ROM 1 (128 KB, `342-0077-b` in `apple2gs.zip`, the MiSTer core's `boot1.rom`) can be loaded with
`Load ROM1` and selected with `ROM Version`.

The hard disks are ProDOS images (`.HDV`, `.PO`, not `.2MG`) of up to 32 MB, mounted with `Mount HDD 1` and
`Mount HDD 2`; the IIgs boots from them (slot 7). `APPLE2GS.HD0` and `APPLE2GS.HD1` in the root folder
are mounted automatically.

The floppy drives take WOZ images (`.WOZ`, versions 1 and 2), mounted with `Mount 3.5 Floppy` and
`Mount 5.25 Floppy`. Flux tracks (WOZ 2.1) aren't used: such images are read from their normal tracks.
Other formats (`.2MG`, `.PO`, `.DSK`, DiskCopy) can be converted to WOZ with CiderPress II. Changed tracks
are written back to the image when the drive motor stops. The IIgs boots from a hard disk before the
floppies: to boot a floppy, unmount the hard disks or choose the startup slot in the Control Panel.

Keys: Alt is Command (Open Apple) and the Windows key is Option. Ctrl-F11 is Reset, Ctrl-Alt-F11 a
cold start and Ctrl-Alt-Esc opens the Desk Accessories menu (Control Panel). With the keyboard mouse or
joystick emulation on (Num Lock), the left Ctrl, Shift, Alt and Windows keys are fire buttons: use the
right ones, or turn the emulation off.

OSD entries:
- ROM Version: ROM3 (default) or ROM1. Changing it restarts the machine.
- Force Self Test: runs the ROM self test on the next reset.
- Scanlines.
- Warm Reset: like Ctrl-Reset.
- Reset: cold start.

# LEDs
- LED0: ROM download in progress
- LED1: Hard disk or floppy image access
- LED2: CPU waiting for the slow RAM
- LED3: the ROM in the SDRAM is wrong (read-back check after the download and on each Reset)

# Known issues
- Some 5.25" disks fail to boot now and then: The Apple at Play (WOZ 1 and WOZ 2) often stops with
  "UNABLE TO LOAD PRODOS", while other disks, such as the DOS 3.3 System Master, usually boot. How often
  it happens changes from one build of the core to another. Once a disk has booted, it reads correctly.
- Force Self Test stops at test 06 (System Bad 0601xxxx), the serial ports, which aren't implemented.
  The tests before it (ROM, RAM) pass.
- The speaker (Apple II sound) is noisy: it isn't filtered before the audio output.

# Changelog
- 0.1. Initial release
