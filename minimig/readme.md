# Information
Amiga core with the OCS, ECS and AGA chipsets, based on [Minimig AGA](https://github.com/minimig-dev/MinimigAGA-MiST-TC64)
Core Id: minimig

# How to run
A Kickstart ROM named KICK.ROM is needed on the root of the SD-Card. Another one can be selected in the menu.
- ROMs of 256 KB, 512 KB and 1 MB work. Dumps with a few extra bytes are rejected.
- Files made to be loaded in RAM (for ReKick or similar programs) don't work as a Kickstart.

Floppy images (.ADF) and hard disk images are selected in the menu. CD images can be selected too, but they have not been tested yet.

# Suggested settings
| Use | Kickstart | CPU | Chipset | Chip / slow / fast RAM | Turbo |
|---|---|---|---|---|---|
| Old A500 games | 1.3 | 68000 | OCS | 0.5 / 0.5 / none | none |
| Later OCS and ECS games | 2.05 or 3.1 | 68000 | ECS | 1.0 / 0.5 / none | none |
| AGA games and demos | 3.1 | 68EC020 or 68020 | AGA | 2.0 / none / 4.0 | none or BOTH |
| Workbench 3.1 | 3.1 | 68020 | AGA | 2.0 / none / Maximum | BOTH |

Some AGA demos need the speed of Turbo BOTH. Nexus 7 (Andromeda) stays in the galaxy forever without it.

# Memory
Up to 2 MB of chip RAM and 1.5 MB of slow RAM. The fast RAM depends on the powerpack, which is detected at the start:

| Fast RAM in the menu | Without powerpack | With powerpack |
|---|---|---|
| 2.0 MB, 4.0 MB | 2 MB, 4 MB | 2 MB, 4 MB |
| 8.0 MB (68000, 68010, 68EC020) | 4 MB | 8 MB |
| Maximum (68020) | 4 MB | 12 MB |

- The programs count the slow RAM as fast RAM.
- With a 1 MB Kickstart use 1.0 MB of slow RAM at most.
- With more than 4 MB of fast RAM some monitors can show a little noise on the picture while the memory of the powerpack is in use. Choose 4.0 MB to avoid it.

# Changelog
- 0.8. New base with many fixes for games and demos, faster hard disks, second IDE channel and CD images. Up to 12 MB of fast RAM with the powerpack. More colours on the VGA output with AGA
- 0.7. Fast RAM no longer overlaps the slow RAM and the Kickstart. The 68EC020 CPU option works
- 0.6. Expose TX and RX to the AUX connector
- 0.5. Check RAM and Fast RAM supported
- 0.4. Kickstart loads now with fast RAM
- 0.3. Slight memory changes. Seems to load the kickstart more safely
- 0.2. Sound support added
- 0.1. Initial version. No sound support
