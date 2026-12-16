# Information
MITS Altair 8800, the computer of 1975, with its front panel and a terminal, 63 KB of RAM and the Turnkey monitor at
address FD00. It does not need the powerpack. There are no disk drives yet.

Based on the Altair 8800 core for MiSTer, by Fred VanEijk and Cyril Venditti, and on the IMSAI 8080 core for Calypso.

# How to run
No additional ROM file is needed. The computer starts stopped, at address 0000, with the keyboard for the panel.

To run a program, choose the file with `Load Program` and press RUN (Z). The program goes to address 0000. There are
some in the `releases` folder of the Altair8800_MiSTer project, with extension ROM.

## Altair BASIC
1. Load `basic4k32.rom`.
2. Set the sense switches 15, 14, 13, 12, 11, 10 and 8: keys 1, 2, 3, 4, 5, 6 and 8.
3. Press RUN (Z) and then Control-F1, to give the keyboard to the terminal.
4. Press Enter at MEMORY SIZE? and TERMINAL WIDTH?, and answer Y to WANT SIN?. With N it asks for other functions, to
   leave more memory free.

BASIC wants capital letters: use Caps Lock.

## Kill the Bit
Load `killbits.rom` with all the switches down and press RUN. A lit bit goes around the lights A15 to A8. Move the
switch under it up and down (keys 1 to 8) at the right time to turn it off; a miss turns on another one.

## Turnkey monitor
Set the switches 15 to 10 and 8 (address FD00), press EXAMINE (D) and RUN (Z). Its commands are M (see and change
memory), D (dump) and J (jump), with addresses of six octal digits.

# Keys
Control-F1 gives the keyboard to the panel or to the terminal. Control-F2 swaps their places on the screen.

With the panel, the upper row of keys moves the switches up and the lower one moves them down:

| Key | Switch |
|---|---|
| 1 to 8 | 15 to 8, address and sense |
| Q to I | 7 to 0, address and data |
| A, Z | STOP, RUN |
| S or X | SINGLE STEP |
| D, C | EXAMINE, EXAMINE NEXT |
| F, V | DEPOSIT, DEPOSIT NEXT |
| G | RESET |

To leave a HLT instruction hold STOP and press RESET. CLR, PROTECT, AUX and OFF do nothing.

## OSD entries
- Load Program: copies a file to the memory, from address 0000. The rest of the memory does not change.
- Terminal Color: white, green, amber or cyan. It is grey while the keyboard is for the panel.
- Flashing Cursor.
- Reset: resets the computer and the switches, not the memory.

# LEDs
- LED0: off while a file is being loaded

# Changelog
- 0.1. Initial release
