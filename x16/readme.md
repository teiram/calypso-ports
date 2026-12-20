# Information
Commander X16 port, based on the [MiSTer core](https://github.com/vinej/X16_Mister). Work in progress.

This version only has the video chip (VERA), the CPU and a test of the memories. It shows two layers and 128 sprites
that move, and the errors found. All the counters of errors have to stay at 0000.

Some sprites lose lines where there are many of them together. It is the limit of VERA.
## LEDs
- LED 0: the clocks are working
- LEDs 1 to 4: step of the test. 1 and 2 low RAM, 3 video RAM, 4 preparing the picture
- LED 1 blinking and LED 5 on: the test is running
- LED 7: there are errors
- LEDs 1 to 7 blinking: the low RAM does not work

# Changelog
- 0.1. Test of VERA and the SDRAM
