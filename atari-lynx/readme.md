# Information
Atari Lynx port of [AtariLynx_MiSTer](https://github.com/MiSTer-devel/AtariLynx_MiSTer) by Robert Peip.

Differences with the MiSTer core:
- No turbo or fast forward.
- No savestates, rewind or cheats.
- Direct 640x480 VGA output, x4 for horizontal games and x3 for vertical ones.

# How to run
The 512 byte Lynx boot ROM must be provided as `AtariLynx.rom` in the SD card root folder (or core
folder). It can also be loaded with `Load BIOS` in the OSD.

Load a cartridge (`.LNX`, `.LYX`) or a homebrew `.O` file with `Load Cartridge`.

OSD entries:
- Orientation: for the games played with the console upright. It turns the picture and the directions.
- FPS Overlay: display and drawing rates.
- Pause when OSD is open.

Controls (joystick buttons in this order, or the keyboard):

| Control  | Joystick | Keyboard |
|----------|----------|----------|
| Moves    | D-pad    | Cursors  |
| A        | Button 1 | X        |
| B        | Button 2 | Z        |
| Option 1 | Button 3 | 1        |
| Option 2 | Button 4 | 2        |
| Pause    | Button 5 | P        |

# LEDs
- LED0: BIOS or cartridge download in progress

# Changelog
- 0.1. Initial release
