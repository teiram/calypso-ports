# Information

Pass/fail test of the Calypso powerpack PSRAM (ESP-PSRAM64H / APS6404L, 8 MB)
with the common controller `common/psram/psram.sv`, at 108 MHz. Each pass
writes every word of the chip with random data, then reads it back and checks
it three times: word by word, in bursts of 32 words, and in bursts of random
length and address with word and byte writes in between. The data changes every
pass (a few seconds per pass).

To explore clocks and timing settings, use `psram-explorer`.

# How to run

Load the core. The first pass starts ~2.5 s after loading or a reset (the io
controller's SPI traffic right after loading disturbs the PSRAM). Let it run
for a few dozen passes: LEDs 2, 3 and 4 must stay off.

OSD entries:
- SDRAM pins: `Toggling` drives random data on the SDRAM pins at 54 MHz during
  the test, as electrical noise. The SDRAM itself is not used.
- VGA pins: `Toggling` switches all the colour pins on every pixel, as the dithered grey
  of a desktop. `In writes` and `In reads` do it only while the chip is written, or
  only while it is read back (not in the mixed phase).
  Errors are expected with this noise at 108 MHz.
- VGA switch at: edge of the PSRAM clock at which the colour pins switch (the PSRAM is
  sampled on the rising one), all at once or in two steps one clock apart.
- LEDs 2-5: `Data lines` shows on LEDs 2 to 5 which of SIO0 to SIO3 was seen wrong.
- Data: `Random`, or a pattern that switches the four data lines at the same time on
  every clock (`F0F0`) or on every second clock (`FF00`). A change restarts the test.
- Reset: restarts the test.

# LEDs (lit = 1)

| LED | Lit |
|-----|-----|
| 0   | progress: toggles twice per write or read sweep |
| 1   | reading back |
| 2   | an error was seen in the word by word reads (until reset) |
| 3   | an error was seen in the burst reads (until reset) |
| 4   | an error was seen in the mixed reads and writes (until reset) |
| 7-5 | pass count |

# Changelog

- 0.1. Whole-chip random data test with common/psram
- 0.2. Common controller with two clocks less read latency
- 0.3. Burst reads, mixed reads and writes, SDRAM and VGA pin noise and data pattern options
