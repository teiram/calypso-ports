# Information

PCXT port based on this implementation [by somhi](https://github.com/somhi/PCXT_DeMiSTify)
# Current status

No known issues at this point.

# How to run

The following files are needed on the root folder of the SD-Card:
- PCXT.ROM and PCXT.R01 for the PCXT BIOS (same file duplicated).
- PCXT.R02 for the TANDY BIOS.
- PCXT.R03 for the XT-IDE BIOS (needed to load the OS).
- PCXT.HD0 and PCXT.HD1 for the hard disk images. These are only found in the root folder.

# Composite video

Set Composite to On in the Video menu to get the CGA composite signal (NTSC) on the RCA
output. Games that use the CGA artifact colors show them as on a composite monitor. With
VGA+Compos set to Off the OSD is also visible on the composite output.

# Changelog

- 0.5. Composite video fixed, with the right colors. The Display option works again
- 0.4. TOP cleanup and better video setup
- 0.3. Update framework. Big OSD
- 0.2. First working version
- 0.1. Initial port

