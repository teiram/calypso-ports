# Information

Pass/fail test of the Calypso powerpack PSRAM (ESP-PSRAM64H / APS6404L, 8 MB)
with the common controller `common/psram/psram.sv`, at 108 MHz. Each pass
writes every word of the chip with random data, then reads every word back
and checks it; the random sequence changes every pass (about 2 s per pass).

To explore clocks and timing settings, use `psram-explorer`.

# How to run

Load the core. The first pass starts ~2.5 s after loading or a reset (the io
controller's SPI traffic right after loading disturbs the PSRAM). Let it run
for a few dozen passes: LED 2 must stay off. OSD: Reset restarts the test.

# LEDs (lit = 1)

| LED | Lit |
|-----|-----|
| 0   | progress: toggles twice per write or read sweep |
| 1   | reading back |
| 2   | an error was seen (until reset) |
| 7-3 | pass count |

# Changelog

- 0.1. Whole-chip random data test with common/psram
- 0.2. Common controller with two clocks less read latency
