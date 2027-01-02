# Information
The Dimension 68000 (Micro Craft, Dallas, 1983) is a computer with a 68000 and CP/M-68K, sold as the one that could be all the
others: with a card for each processor it ran the programs of the CP/M computers, the Apple II and the IBM PC. This core has:

- 68000 at 7.16 MHz, with 256 KB, 512 KB or 8 MB of RAM.
- Text in all the modes of the 6845, and graphics of 640x240, 320x240 and 640x480 with 16 composite colors.
- Two 5.25" floppy drives and the hard disk card.
- The Z80 card, for CP/M-80, Kaypro II and Cromemco programs.
- The 6512 card, for Apple II programs.

Port of the [MiST core](https://github.com/rwmist-devel/Dimension68K_MiST) by Shaeon (Carlos Palmero).

# How to run
Copy `DIM68K.ROM` to the root of the SD card or to the folder of the core. The screen stays black without it.

Choose a system disk with `Drive A`. The computer reads it when it starts: use `Reset` if it was already on. The disks of Micro Craft
are in [bitsavers](https://bitsavers.org/bits/MicroCraft/). In CP/M-68K 1.24, `basic logo.bas` is a good first program, and `basic colordem.bas` shows
the 16 colors with their names.

## Floppy disks
The disks are DSK images without a header. Programs can write to them and format them, always with the format that the image
already has. The format is known by the size:

| Size | Cylinders, sides, sectors |
|---|---|
| 409,600 | 40, 2, 10. The usual one |
| 819,200 | 80, 2, 10 |
| 163,840 and 327,680 | 40, 1 or 2, 8 |
| 184,320 and 368,640 | 40, 1 or 2, 9 |
| 204,800 | 40, 1, 10. Kaypro II |
| 655,360 and 737,280 | 80, 2, 8 or 9 |

IMD and TD0 images have to be converted with another
[script](https://github.com/rwmist-devel/Dimension68K_MiST/blob/main/tools/disk2dsk.py) of the original core:

```
python3 disk2dsk.py disk.imd
```

## Hard disk
`Hard Disk` takes an image of raw sectors (IMG or HDF). Choose it before the computer starts, or use `Reset` after it. This
[script](https://github.com/rwmist-devel/Dimension68K_MiST/blob/main/tools/mkhd.py) makes an empty disk of 22 MB, that is the drive
`I:` of CP/M-68K 1.2.40:

```
python3 mkhd.py hd22.img
```

## Z80 card
The programs `CPM80`, `KAYPRO` and `CROMEMCO` of the *Emulation* disks use it.

## Apple card
The program `APPLE` of the *Emulation* disks makes an Apple ][+ with 64 KB:

1. Type `apple` in CP/M.
2. In the configuration menu, change the disk of `Drive A` for one of Apple and press Enter. The first time it has to be the *DOS 3.3
   System Master*, because the program takes the BASIC and the monitor from it.
3. For another disk, change it in `Drive A` and type `PR#6`.

To start without the System Master, press Ctrl-Alt-Del and then F1 to save what was taken from it in the file `APCODE.O`. F9 loads it in the
configuration menu.

The disks are DOS 3.3 images of 143,360 bytes, with the extension DSK.

## Options
- `Drive Speed`: Fast does not wait for the disk to turn.
- `Write Protect`: for one drive or both.
- `Memory`: 512 KB, 256 KB or 8 MB (the last 64 KB are not available). A change starts the computer again. CP/M-68K 1.24 comes set up for 256 KB:
  its file `README.1ST` tells how to change it.
- `CPU`: 7.16 MHz with the waits of the screen, without them, or 14.3 MHz.
- `Z80 Card`, `Apple Card`: a change starts the computer again.
- `Monitor`: Color, as in a television; a monochrome monitor, that makes the text of the graphics easier to read; or Color Blocks, with a
  color for each four dots.
- `Sync Phase`: with Half Dot the text is sharper in some scalers and converters.
- `Keyboard`: US or Spanish.
- `Paddles`: each joystick is two paddles with two buttons. The first one is the paddles 1 and 2, or 3 and 4 with Swapped.

## Keyboard
| Key | Dimension |
|---|---|
| Keypad `*` | PrtSc |
| Scroll Lock | Break |

The rest of the keys are the same. The keypad starts with the numbers.

# LEDs
- 0: on, and off while the ROM loads
- 1: floppy or hard disk

# Changelog
- 0.3. The modes of 100 columns show the whole line on VGA monitors
- 0.2. All the dots have the same width on VGA monitors
- 0.1. First version
