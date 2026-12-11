# Information
Game & Watch port of [GnW_MiSTer](https://github.com/teiram/GnW_MiSTer) by Pierco.
Only games with the Sharp SM510 work.

# How to run
Load a game `.bin` with `Load Game` in the OSD. Converted games are on archive.org
(https://archive.org/download/gnw-games); `GnW_MiSTer/tools/generator.html` converts
others from MAME ROMs and artwork.

Controls (joystick buttons in this order, or the keyboard):

| Control  | Joystick | Keyboard |
|----------|----------|----------|
| Moves    | D-pad    | Cursors  |
| Jump     | Button 1 | Space    |
| Time     | Button 2 | T        |
| Game A   | Button 3 | 1        |
| Game B   | Button 4 | 2        |
| Alarm    | Button 5 | A        |
| Action 1-3 | Buttons 6-8 | Z, X, C |

Which of them a game uses is stored in its file.

With a USB RTC adapter on the Calypso, the game clock is set to the current time when the
game first shows it after loading or a reset (press `Time`).

# Changelog
* 0.1: first version.
* 0.2: clock from the RTC; timer at the 32768 Hz of the original, so the clock keeps time.
