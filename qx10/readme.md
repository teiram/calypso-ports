# Information
Epson QX-10, with 256 KB of RAM, 128 KB of video RAM, the monochrome board, two disk drives and the MultiFont card.

# How to run
The characters of the MultiFont card must be provided as `QX10.ROM` in the SD card root folder. They can also be loaded with
`Load ROM` in the OSD. The file has the six ROMs of the card, of 16 KB each, in this order: 1A, 2A, 1B, 2B, 3A and 3B. Without
it the computer works, but without the card.

The computer starts from the disk in drive A: choose an image with `Drive A` and it boots.
Without a disk it shows `INSERT DISKETTE`.

Choose the keyboard that the system on the disk expects with `Keyboard`. Most American disks, among them Valdocs and TPM,
use HASCI, and the European ones ASCII. CP/M can tell which one it has enabled in its first screen.

The characters are those of the European computer. American programs draw boxes with others, and TPM fills the screen with
`>` when it clears it. `Load Font` takes the American ROM, `qga.2e`, with the extension ROM or BIN.

## Disks
EDSK images, with the extension DSK. Programs can write to them, but they cannot format them. The sources of the
core have programs that convert ImageDisk files (`tools/imd2edsk.py`) and TeleDisk files (`tools/td02edsk.py`).

## MultiFont card
The European MultiFonts CP/M uses it. Its command `MFONT` shows the text with the characters of the card, and `NORM` goes back
to the normal ones. MFBASIC can also write with all its typefaces.

`MATRIX.DSK` starts CP/M and has a program for the card, `MATRIX`: the keys from 1 to 9 change its speed, S the size of the
letters, and any other ends it. It needs the HASCI keyboard. The disk also has the source, the tools to build it with
`SUBMIT MATRIX`, and WordStar.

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
- Load ROM: loads the characters of the MultiFont card, and restarts the computer.
- Load Font: changes the characters by those of a ROM file of 4 KB.
- MultiFont Card: puts the card in the computer or takes it out. Use `Reset` after changing it.
- Screen: color of the monitor, green, white or amber.
- Persistence: the dots glow for a moment after they go out, as in the original monitor.
- Reset: restarts the computer.

# LEDs
- LED0: off while a file is being loaded
- LED1: on while the motors of the drives are running
- LED2: on while a disk image is read or written

# Changelog
- 0.3. Fix the cursor keys in WordStar. Add a disk with a program for the MultiFont card
- 0.2. Add the MultiFont card. The disks turn and step at the speed of the original. The glow of the dots is shorter,
  and a reset does not light wrong dots
- 0.1. Initial release
