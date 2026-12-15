# Information
Galaksija, the Yugoslav home computer designed by Voja Antonić in 1983. This core follows the circuit of the
original machine, where the Z80 itself draws the screen. There is another Galaksija core for Calypso, based on
Turri's port, with more memory and tape loading.

8 KB of ROM (A and B) and 8 KB of RAM.

Tape loading and sound do not work yet: `Reload ROM`, the tape entry and `Tape Audio` in the OSD do nothing.

# How to run
No additional ROM file is needed. The picture has 50 Hz, the monitor must accept it.

## Keyboard
| Key | Galaksija |
|---|---|
| [ | : |
| Shift+2 | " |
| Shift+; | + |
| Shift+[ | * |
| Left, Backspace | Left, deletes the last character |
| Esc, End | BRK |
| Home | RPT |
| Delete | DEL |
| Page Up | LST |

## OSD entries
- Screen Color: white, green, amber or cyan.
- Break: stops the running program.
- Reset: restarts the computer.

# LEDs
- LED0: off while a file is being loaded

# Changelog
- 0.1. Initial release
