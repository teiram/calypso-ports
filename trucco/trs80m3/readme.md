# Information
TRS-80 Model III, the Tandy Radio Shack computer of 1980, with 48 KB of RAM and four disk drives. Based on the
Multicore core by Fabio Belavenuto and Victor Trucco.

# How to run
No additional ROM file is needed. To start from a disk, choose a system disk (LDOS, NEWDOS/80, TRSDOS 1.3,
MULTIDOS...) for `Disk 0` and then `Reset`. Without a disk in drive 0 the computer starts in BASIC: press Enter at
`Cass?` and `Memory Size?`.

## Disks
JV1, JV3 and DMK images, in single or double density and with one or two sides. The format is recognised by the
contents of the file, so the extension does not matter. Disks for the Model I can be read from some systems, but the
Model III does not start from them.

The computer writes to the image files: keep a copy of the originals. Formatting disks does not work, the system
reports an error.

## Keyboard
The symbols are in the places of a US keyboard.

| Key | Model III |
|---|---|
| Esc, Home | CLEAR |
| Delete | BREAK |
| Backspace, Left | Left, deletes the last character |
| Caps Lock | Shift+6 |

## OSD entries
- Disk 0 to Disk 3: choose the disk images.
- Screen Color: white, green or amber.
- Scanlines: darkens alternate lines of the picture.
- Reset: restarts the computer.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while a disk image is read or written

# Changelog
- 0.1. Initial release
