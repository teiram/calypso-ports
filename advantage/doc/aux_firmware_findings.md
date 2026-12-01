# Findings from running the original aux ROM (kbd_eprom.bin) in a Python MCS-48 emulator

Tools: `tools/aux_emu/` (emu48.py = 8048 core, kb3/kb5 = keyboard harness, run2/run3b = command and
disk scenarios, kbd_eprom.disasm.txt = linear disassembly; tables after ~0x2F4 are data, ignore).

## Pin usage (confirmed by behaviour, not just schematic)
| 8035 pin | Function |
|---|---|
| P2.4 (in) / T1 / INT | Z80 command bits CI-0 / CI-1 / CI-2 (pin high = bit set; firmware reads each twice for debounce) |
| T0 | sector/index hole pulse from the drive (sampled each ~1 ms timer tick) |
| MOVX @R,A (WR strobe) | loads status register 2 (all bits are firmware-defined) |
| P2.2 low pulse | sector-mark latch SET (mark 0->1) ~0.5 ms after the hole's leading edge |
| P2.3 low pulse | sector-mark latch RESET (mark 1->0) ~16.4 ms after the hole -> mark low ~4 ms before next hole |
| P2.1 | motor enable, active low (cmd 5 -> 0; back to 1 about 3 s after last cmd 5) |
| P2.0 | KB INT, high when a key is waiting and cmd 3 enabled it; cleared after the char is read |
| P2.7 | keyboard strobe (active low); column address is on P1.3:0 at the falling edge |
| P1 | keyboard sense rows (8, active low), read after the strobe |
| P2.5 (ALE out in schematic), P1.7:4 | keyboard LED data (All Caps / Cursor Lock), unused so far |

## Behaviour confirmed
* Status 2 is rewritten about every 2 ms (idle value 0Eh, "motors off"); bit 7 toggles on **every** change
  of the 3-bit command, including back to 0 -> edge-triggered, latency 2-5 ms.
* After motors on and a hole train with an index hole 10 ms after hole 9, the firmware reports F at the
  index and then sector k from hole k onward (hole after index = sector 0). Sector number shown during the
  mark-low window is the sector whose slot is ending ("previous sector") - matches the manual.
* Keyboard: 12 columns (0-11) x 8 rows. `tools/aux_emu/keymap_plain.json` has the full unshifted table
  (e.g. RETURN = col 2,row 2; SPACE = 10,7). Modifiers are matrix keys: (0,3)/(0,7) shift, (0,2) ctrl,
  (0,5) cmnd/alt, (0,0)/(0,6) caps-style.

## Boot ROM (boot_eprom.bin) facts
* It is **4 KB** (not 2 KB): first 2 KB code (starts `LD SP,0002; PUSH AF; LD IY,0; ADD IY,SP; LD A,FCh;
  OUT (A2h),A; JP 8011h`), second half contains character-font data. NMI entry at 0066h falls into the
  same path. This confirms the PROM-at-0000h-then-8000h scheme.
* ROM addressing in the RTL is now A[11:0].

## Still unverified
* T48 core port names in `aux_8035.sv`, hole pulse width (2 ms assumed; firmware seems tolerant, but only
  1-4 ms was reasoned about, not swept), real index-hole position.
* The Z80 boot ROM has not been run against the disk model yet (needs a Z80 emulator harness; next step).
