# Information
ZX Next port based on [gyurco's MiST version](https://gitlab.com/gyurco/ZXN_MiST)

# How to run
You need to drop a zxnext.vhd image into the SD Card root directory with the TBBlue distribution

# Video
The output is VGA (31 kHz). For a 15 kHz monitor, set scandoubler_disable=1 in the mist.ini file.

With the 50 Hz modes the monitor has to accept 50 Hz. If it does not, choose 60 Hz in the settings of the Next.


# Changelog
- 0.3. More reliable start: the memory was not always ready
- 0.2. VGA output (31 kHz) and scanlines
- 0.1. Initial release. Only 15 kHz video output
