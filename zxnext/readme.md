# Information
ZX Next port based on [gyurco's MiST version](https://gitlab.com/gyurco/ZXN_MiST)

# How to run
A zxnext.vhd file must be in the root folder of the SD card, with the TBBlue distribution. It does not work in the core's
folder nor with other names: the first test versions used zxn.vhd, rename it.

An image with any name and in any folder can be used with Mount SD. Then use Reset.

The image is like the SD card of a Next:
- A VHD of fixed size, not dynamic, or a raw image
- With a MBR partition table, not GPT, and FAT16 or FAT32 in the first partition

With "Error mounting SD card!" the image was not found, or it is not like this.

# Date and time
The Next takes them from the RTC of the Calypso. They cannot be changed from the Next.

# Video
The output is VGA (31 kHz). For a 15 kHz monitor, set scandoubler_disable=1 in the mist.ini file.

With the 50 Hz modes the monitor has to accept 50 Hz. If it does not, choose 60 Hz in the settings of the Next.


# Changelog
- 0.4. Mount SD option, date and time, and the right size for the images of 4 GB and more
- 0.3. More reliable start: the memory was not always ready
- 0.2. VGA output (31 kHz) and scanlines
- 0.1. Initial release. Only 15 kHz video output
