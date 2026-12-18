# Information
Epson QX-10, with 256 KB of RAM, 128 KB of video RAM, the monochrome board and two disk drives.

# How to run
No additional ROM file is needed. The computer starts from the disk in drive A: choose an image with `Drive A` and it boots.
Without a disk it shows `INSERT DISKETTE`.

Choose the keyboard that the system on the disk expects with `Keyboard`. Most American disks, among them Valdocs and TPM,
use HASCI, and the European ones ASCII. CP/M can tell which one it has enabled in its first screen.

The characters are those of the European computer. American programs draw boxes with others, and TPM fills the screen with
`>` when it clears it. `Load Font` takes the American ROM, `qga.2e`, with the extension ROM or BIN.

## Disks
EDSK images, with the extension DSK. Programs can write to them, but they cannot format them. `tools/imd2edsk.py` in the
sources of the core converts ImageDisk files (IMD).

## Keyboard
Letters, digits and the numeric keypad are in their places. The other keys are:

| Key | ASCII | HASCI |
|---|---|---|
| Esc | ESC | STOP |
| F1 to F10 | F1 to F10 | HELP, COPY DISK, UNDO, STORE, RETRIEVE, PRINT, INDEX, MAIL, MENU, CALC |
| F11 | MF1 | SCHED |
| Scroll Lock | BREAK | DRAW |
| Num Lock | PAUSE | |
| Print Screen | SCRN DUMP | DEC TAB |
| Insert | INS | INSERT |
| Delete | DEL | delete to the right |
| Home | HOME | BOLD |
| End | CLS | ITALIC |
| Page Up | HELP | STYLE |
| Page Down | LF | SIZE |
| Caps Lock | CAPS LOCK | SHIFT LOCK |
| Alt | GRPH SHIFT | GRPH SHIFT |
| ' | : and * | ' and " |
| = | ^ and ~ | = and + |
| ` | @ | ^ |

In the ASCII keyboard the symbols with Shift are those of the original: " is Shift and 2, and = is Shift and -.

## OSD entries
- Drive A, Drive B: choose the disk images.
- Keyboard: ASCII or HASCI.
- Load Font: changes the characters by those of a ROM file of 4 KB.
- Screen: color of the monitor, green, white or amber.
- Persistence: how long the dots glow after they go out. Original is like the phosphor of the original monitor, more than
  3 seconds, and Off shows the picture without glow.
- Reset: restarts the computer.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motors of the drives are running
- LED2: on while a disk image is read or written

# Changelog
- 0.1. Initial release
