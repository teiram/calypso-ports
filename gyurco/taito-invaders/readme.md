# Information
Space Invaders arcade core ported from this [MiST Core](https://github.com/gyurco/Mist_FPGA/tree/master/Arcade_MiST/Midway-Taito%208080%20Hardware)

Core Id: invaders

# How to run
Each game needs its ARC file, its ROM file and the core, in the core or SD root folder. Start the ARC file.

The ARC files look for the core as invaders.rbf: rename it if it has the version in the name. The ROM files are made from MAME ROM sets with the [mra tool](https://github.com/mist-devel/mra-tools-c) and the MRA files:

    mra -z <folder of the ROM sets> "<game>.mra"

| Game | ROM file |
|---|---|
| 280Z-ZZAP (US) | 280ZZZAP.ROM |
| Amazing Maze | MAZE.ROM |
| Attack Force | ATTACKFC.ROM |
| Balloon Bomber | BALLBOMB.ROM |
| Blue Shark | BLUESHRK.ROM |
| Boot Hill | BOOTHILL.ROM |
| Bowling Alley | BOWLER.ROM |
| Checkmate | CHECKMAT.ROM |
| Claybuster | CLAYBUST.ROM |
| Clowns | CLOWNS.ROM |
| Cosmo | COSMO.ROM |
| Desert Gun | DESERTGU.ROM |
| Dog Patch | DOGPATCH.ROM |
| Galaxy Wars (Universal, Set 1) | GALXWARS.ROM |
| Gun Fight | GUNFIGHT.ROM |
| Laguna Racer | LAGUNAR.ROM |
| Lunar Rescue | LRESCUE.ROM |
| Lupin III (Set 2) | LUPIN3A.ROM |
| Ozma Wars | OZMAVARS.ROM |
| Polaris | POLARIS.ROM |
| Sea Wolf (Set 1) | SEAWOLF.ROM |
| Shuffleboard | SHUFFLE.ROM |
| Space Chaser | SCHASER.ROM |
| Space Invaders Part II (Taito, Bigger ROMs) | INVADPT2.ROM |
| Space Invaders | INVADERS.ROM |
| Space Laser | SPCLASER.ROM |
| Space Walk | SPACWALK.ROM |
| Vortex | VORTEX.ROM |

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
