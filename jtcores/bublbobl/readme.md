# Information
Bubble Bobble and Tokio arcade core ported from [jotego](https://github.com/jotego/jtcores.git)

Core Id: jtbubl

# How to run
Needs the bublbobl.rom or the tokio.rom and a proper ARC file in the core or SD root folder
You need to either update/rename the core file to jtbubl.rbf or change its reference in the ARC file accordingly

# Screen rotation
Tokio is vertical. With the powerpack, **Screen Rotation** turns the picture for a horizontal monitor. It's on by default. Without the powerpack, or on a 15 kHz screen, the picture isn't rotated.

On a monitor turned on its side, set **Screen Rotation** and **Rotate controls** to No.

The rows of the rotated picture are blended to keep the scroll smooth. The **linear** video mode blends the columns too.

# Changelog
- 0.1. First release.
- 0.2. Smooth scroll in the rotated picture
