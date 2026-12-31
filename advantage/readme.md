# Information
North Star Advantage port. The Z80 runs the genuine boot PROM and the 8035 auxiliary
processor runs the genuine keyboard/disk firmware (T48 core). The floppy controller
serves two drives, each a raw disk image mounted from the OSD, with reads and writes.

# How to run
Place the files ADVANTAGE.ROM (boot ROM) and ADVANTAGE.R01 (aux ROM) in the SD Card root folder or the core folder. Alternatively you can load them by:
* `F0` Load Boot ROM: `boot_eprom.bin` (4096 bytes)
* `F1` Load Aux ROM: `kbd_eprom.bin` (2048 bytes)
* `S0` Load Disk 1 and `S1` Load Disk 2 (CP/M `A:` and `B:`): raw images of 512-byte
  sectors, 10 sectors per track, 35 cylinders (179200 bytes single sided, 358400 bytes
  double sided), with the `.DSK` extension. Writes go back to the image files.

At the `LOAD SYSTEM` prompt press ENTER to boot from the disk.

# Keyboard
The cursor keys are the ones of the keypad of the Advantage: they give 8, 2, 4 and 6.

# LEDs
| LED | |
|-----|-|
| 0 | off while a ROM is downloading |
| 1 | a disk image mounted |
| 2 | drive motor on |
| 3 | sector read completed |
| 4 | read error: address byte rejected, field aborted or disk WAIT watchdog |
| 5 | sector write committed |
| 6 | sector being written back to the SD image |
| 7 | aux processor running |

LEDs 3-6 are stretched to ~100 ms.

# Development
* `doc/disk_protocol_findings.md`: disk protocol, as reverse engineered from the
  PROM, the CP/M loader and the 8035 firmware, and the history of the port's disk path.
* `tools/lint`: verilator lint and iverilog testbenches (`tools/lint/README.md`).
* `tools/boot_sim`: Python co-simulation of the genuine PROM and 8035 firmware against
  the RTL disk model (`run_rtl.py` boots CP/M, `run_write.py` writes and verifies sectors,
  `run_drive2.py` reads and writes drive B).
* `tools/aux_emu`: 8035 firmware emulator and disassembly.

# Changelog
- 0.2. Cursor keys and keypad. Speaker with a low-pass filter. SDRAM timing fixed.
- 0.1. Initial release: genuine boot PROM and 8035 firmware, two drives with read/write disk images, parity self test, VGA-compatible 640x240 video.
