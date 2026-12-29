# Information
Xerox Alto II XM, the computer of Xerox PARC (1973) that introduced the bitmapped screen, the mouse and the windows. It has 256K
words of memory, two Diablo 31 disk drives of 2.5 MB, a portrait screen of 606x808 pixels, and 3K of control RAM, or the second
microcode ROM for the programs written in Mesa.

The core is written from the Alto Hardware Manual and runs the original microcode of Xerox. The [ContrAlto](https://github.com/livingcomputermuseum/ContrAlto)
and [palo](https://github.com/hsnaves/palo) simulators were the reference to check it. The Ethernet
interface is there because some programs need it, but it is not connected to any network.

# How to run
Choose a disk image with `Disk Drive 0`. The file has to be a `.dsk` of 2,601,648 bytes. The Alto starts by itself when the first
disk is loaded, and shows the Executive after some 9 seconds: type `?` for the list of files, and the name of a program and Return to
run it. The games that are `.boot` files start with `bootfrom galaxian.boot`, and Smalltalk-76 with `resume xmsmall.boot`.

In the commands with an arrow, leave a space at each side of it: `copy new.txt ← old.txt`.

Chess waits for a network server before it shows the board: it takes about a minute.

To leave a program without an exit, choose `Reset`.

Smalltalk-80 is in the disk `maststlk.dsk`: `altost80 altost80feb8.im`. It takes about a minute.

`Control Store` chooses between two versions of the Alto II: 1K of microcode ROM and 3K of RAM, or 2K of ROM, with Mesa in the second
half, and 1K of RAM. It changes with the next `Reset`. Smalltalk-80 and Othello need the 3K of RAM, and the Mesa programs run in both.

`Disk Drive 1` is for a second disk. The disks can be changed with the Alto on. Choose `Reset` to start from another disk in drive 0.

The programs write to the disks and the changes go to the files on the SD card: keep a copy of the images. Don't switch off the board
while LED 2 is on.

The picture has a dot for each of the 606x808 pixels of the Alto. Choose with `Screen` the mode that looks best: 1440x900, 1280x1024,
1152x864, that shows it biggest, or 1600x900. The native one of the monitor is the sharpest.

If the monitor puts the picture at one side, it is because it took the edge of the page as the edge of the screen. Choose
`White Frame` or `Gray` in `Border` and use the auto-adjust of the monitor.

## Keyboard
The letters, numbers and symbols are in the places of a US keyboard.

| Key | Alto |
|---|---|
| ` or cursor left | ← |
| Delete | DEL |
| F10 | LF |
| Caps Lock | LOCK |
| F7, F8, F9 | Blank keys: top, middle and bottom |

## Mouse
The Alto uses the three buttons. Alt works as the middle one, for the mice without it.

# LEDs
- 0: on, and off while a disk image loads
- 1: SD card
- 2: there are changes that are not on the SD card yet

# Changelog
- 0.3. The 3K control RAM is the default
- 0.2. 3K control RAM option, for Smalltalk-80
- 0.1. First version
