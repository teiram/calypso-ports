# Information
1943, 1943 Kai and 1943 Mark II arcade core ported from [jotego](https://github.com/jotego/jtcores.git)

Core Id: jt1943

# How to run
Needs the 1943.rom, 1943kai.rom or 1943mii.rom and a proper ARC file in the core or SD root folder
You need to either update/rename the core file to jt1943.rbf or change its reference in the ARC file accordingly

# Screen rotation
The game is vertical. With the powerpack, **Screen Rotation** turns the picture for a horizontal monitor. It's on by default. Without the powerpack, or on a 15 kHz screen, the picture isn't rotated.

On a monitor turned on its side, set **Screen Rotation** and **Rotate controls** to No.

The rows of the rotated picture are blended to keep the scroll smooth. The **linear** video mode blends the columns too.

Use the ARC file of this version. Settings saved with version 0.1 keep the rotation off: change it in the OSD and save them again.

# Changelog
- 0.1. First release.
- 0.2. Screen rotation with the powerpack
- 0.3. OSD with 16 lines, 1943 Kai and 1943 Mark II, no rotation on 15 kHz screens
- 0.4. Smooth scroll in the rotated picture
