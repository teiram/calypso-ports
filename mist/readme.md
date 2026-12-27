# Information
Atari ST, STE and Mega STE core based on [MiSTery](https://github.com/gyurco/MiSTery)
Core Id: mist

# How to run
A TOS image named TOS.IMG is needed on the root of the SD-Card. Another one can be selected in the menu, System, TOS.
- TOS 1.00 to 1.04 (192 KB) are for the ST, 1.06 and 1.62 for the STE and 2.06 for the Mega STE. Select the machine in the menu, Audio / Video, Chipset, and do a Cold boot.
- DISK_A.ST and DISK_B.ST on the root are inserted in the drives at the start. Without a disk in drive A the TOS takes longer to start.
- HARDDISK.HD on the root is used as the hard disk ACSI0. Other images are selected in the menu, Storage.
- Save config keeps the settings.

The memory goes up to 4 MB: the options of 8 and 14 MB also give 4 MB.
The CPU is always a 68000: the option of the menu has no effect.

# MIDI
With USB I/O set to midi in the System menu, the MIDI output is played by the internal General MIDI synth, mixed with the sound of the computer. There is no MIDI input.

# Changelog
- 0.3. Fast floppies and MIDI output with the internal synth (both need firmware 0.33). Hard disk fixes from upstream. Cubase dongles enabled. Memory limited to 4 MB
- 0.2. First release
