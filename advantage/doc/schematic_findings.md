# What the main-board schematics (sheets 1-6) and keyboard schematic tell us

Read from the uploaded images; items marked (?) are my best reading of a small/blurry detail.

## Confirmed
* **I/O address decoder (12C, 74LS138, sheet 6)** outputs: DISK I/O, LD DIS SSR (start scan), LD MAP,
  CLR DISP FLAG, CLR NMI, RD STAT 2, RD STAT 1, LD CONT = I/O 80,90,A0,B0,C0,D0,E0,F0. Matches `advantage_sys.sv`.
* **Memory map registers (13D, 74LS670, 4x4)**: data inputs are BD7, BD2, BD1, BD0 -> page = {bit7,bit2,bit1,bit0}. Matches.
* **Main RAM (sheet 5)**: 4 RAS banks selected by MRA15/MRA14 (= page bits 1:0), enabled by EN MAIN. Matches.
* **Boot-ROM forcing**: an "EN BOOT FLAG" flip-flop (14C) feeds the I/O select PROM (13M); the PROM
  table in the manual is consistent with "memory READ while EN BOOT is set -> RD BOOT for every address".
  This supports README assumption 3.
* **Auxiliary processor = 8035 (or 8048, location 18C) + external 2716 (18F) = 2 KB aux ROM**, with
  address latch 17E (74LS373, ALE). Note 9: 17E/18F are omitted if an 8048 with internal ROM is fitted.
  -> your "disk controller ROM" is this 2 KB image.
* **8035 clock**: external 4 MHz (sheet 5/6 "4MHz") into XTAL2/XTAL1 inverter pair. RESET = /IO RES (control bit 4).
* **Z80 -> 8035 commands**: control bits CI-0, CI-1, CI-2 (bits 0-2) go to the 8035 test inputs
  (T0 / T1 / INT, (?) exact order). The firmware therefore polls them with JT0/JT1/JNI, which supports the
  "edge-triggered, ~ms polling" model.
* **I/O status register 2 (17F, 74LS374-type)**: D inputs are the 8035 BUS (DB0-7), clocked by the 8035 WR strobe,
  output-enabled by RD STAT 2. So *every* bit of status 2 (ack toggle, key flags, sector nibble...) is just
  whatever the aux firmware last wrote with MOVX. A real 8035 core needs no decoding of those bits.
* **Keyboard**: 8035 P1 = KBD D7..D0 (D3..D0 double as AD3..AD0), P27 -> KBD STB, P25 -> KBD ALE (both via inverters).
  Keyboard (Keytronic 35-02259): Z2 decodes a 4-bit column address (A0-A3, strobed), Z1 returns 8 row sense lines
  on D0-D7; D4-D7 also drive the ALL CAPS / CURSOR LOCK LED flip-flops (Z3, 74LS73).
  -> keyboard is a 16 x 8 matrix scanned by firmware (key numbers in manual Appendix A).
* **INT4S (keyboard 4-key reset NMI request) = 8035 P24 (pin 35)**.
* **Disk side**: drive connector J9 has READ DATA/CLOCKS, SECTOR PULSE, WRITE PROTECT, TRACK 00 (via 74LS14 buffers),
  and outputs WRITE DATA, WRITE GATE, DE SEL, DIRECTION, STEP, SEL DK1/2/4?, MOTOR EN. Sector-pulse conditioning
  uses 13C/12F (74LS279) latches that produce SECTOR MARK (status 1 bit 6) and "S PULSE".
* **Auxiliary register 13E (74LS175)** is loaded from the 8035 BUS and produces SPW1/SPW2 (sector pulse width select)
  and, I think, the motor enable.
* **Video**: dot clock comes from a phase-locked VCO (74S124, sheet 2) locked to FL SYNC/PL SYNC, with CELL CLK = dot/8;
  horizontal timing from two 256x4 PROMs (HTIML/HTIMH), vertical from VTIM (60 Hz) / VTIM50 (50 Hz). PROM
  contents are not on the schematic, so the original raster timing can't be derived from these drawings.

## Still unknown (blocks a faithful T48 integration)
1. Which 8035 input carries the **sector hole / index pulse** and which pins/bus addresses read the disk status
   (track 0, write protect). Only T0/T1/INT/P23/P26 are unaccounted for and I can't trace them at this resolution.
2. How MOVX addresses (P2 bits) select the status-2 latch vs. the auxiliary register 13E vs. the drive-control path.
3. The exact key-number -> matrix-position map (the Keytronic matrix drawing is partly legible only).

## What to send next to finish it
* The **aux ROM dump (2 KB)** and the **boot ROM dump (2 KB)**: with the 8035 code I can read how it uses T0/T1/INT,
  which P2/BUS addresses it writes/reads, and how it times sector pulses - that resolves 1 and 2 directly.
* A higher-resolution crop (or just the PDF page) of sheet 3 around 18C, 13C, 12F and 13E if you have it.
