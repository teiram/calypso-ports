# Information
Donkey Kong arcade core ported from this [MiST Core](https://github.com/gyurco/Mist_FPGA/tree/master/Arcade_MiST/Nintendo%20Radar%20Scope%20Hardware)

Core Id: dkong

# How to run
Each game needs its ARC file, its ROM file and the core, in the core or SD root folder. Start the ARC file.

The ARC files look for the core as dkong.rbf: rename it if it has the version in the name. The ROM files are made from MAME ROM sets with the [mra tool](https://github.com/mist-devel/mra-tools-c) and the MRA files:

    mra -z <folder of the ROM sets> "<game>.mra"

| Game | ROM file |
|---|---|
| Donkey Kong 3 (bootleg) | DKONG3B.ROM |
| Donkey Kong Junior | DKONGJR.ROM |
| Donkey Kong | DKONG.ROM |
| Pest Place | PESTPLCE.ROM |
| Radar Scope | RADARSCP.ROM |

# Screen rotation
**Orientation** turns the picture of the vertical games for a horizontal monitor. The ARC files turn it on, in the right direction. Only for VGA (31 kHz), not at 15 kHz. The rows of the rotated picture are blended, so that all look the same height. **Rotation filter** does the same with the columns, the ARC files turn it on.

On a monitor turned on its side, set **Orientation** to Vertical and use **Rotate Controls** if the directions need it.

# Controls
| Key | Use |
|---|---|
| Esc, 5 | Coin |
| F1, 1 / F2, 2 | One / two players |
| Arrows | Move |
| Ctrl, Alt, Space | Buttons 1, 2, 3 |

The joysticks work too. The **Switches** menu has the DIP switches of each game. Reset the game after changing them.

# LEDs
LED 0 is on, and off while the ROM loads.

# Changelog
- 0.1. First release.
