# Information
Sinclair QL (1984) port, from the core of Shaeon (Carlos Palmero) for the MiST family
(https://github.com/rwmist-devel/QL_MiST), based on the [MiSTer core](https://github.com/MiSTer-devel/QL_MiSTer).
It has:
* The Trump Card of Miracle Systems: up to 896 KB of RAM and three floppy drives of 720 KB.
* Two microdrives (read only) and the QL-SD.
* The QSound sound card, with an AY-3-8910.
* The OS card of QICT, for CP/M-68K.

# How to run
Copy these files to the root of the SD card or to the folder of the core:

| File | Contents |
|------|----------|
| QL.ROM | The operating system, 48 KB, or 64 KB with a ROM for the cartridge port (QL-SD, Toolkit II...). Needed |
| QL.R01 | The ROM of the Trump Card, 32 KB. Needed for the floppy drives |
| QL.R02 | The ROM of the Gold Card, for the 4096K mode. Optional |
| QL.R06 | The ROM of the QSound, 8 KB. Optional |
| QL.HD1, QL.HD2, QL.HD3 | Floppy images that are mounted at the start. Optional |

The ROMs are not included, except `QL.R02`:
* `QL.ROM`: download `jsrom.zip` from the
  [QL pages of Dilwyn Jones](https://www.sinclairql.net/djw/qlrom/index.html), and rename `js.rom` to `QL.ROM`. Minerva
  works too, `min198_qem_rom.zip` in the same page.
* `QL.ROM` for the QL-SD: download `MiSTer_QL_OS_qlsd109.zip` from the
  [page of Marcel Kilgus](https://www.kilgus.net/ql/mister/), that has the driver too, and rename `js_qlsd109.rom` to
  `QL.ROM`.
* `QL.R01`: download `tc219.zip` from the page of Dilwyn Jones, and rename `tc219_bin` to `QL.R01`. It
  has the Toolkit II.
* `QL.R06`: download `Qsound_V1.94.rom` from the
  [QSound clone of Álvaro Alea](https://github.com/alvaroalea/QL_QsoundQprint_clone/tree/main/ROM), and rename it.

The QL starts with F1 (monitor) or F2 (TV). Without `QL.R01` there are no floppy drives, and all the rest works. Some
versions of the operating system show `No floppies: QL.R01 is missing`.

# OSD
* Mount FLP1, FLP2, FLP3: floppy images.
* Mount QL-SD: a WIN image. Without it, the QL-SD uses the whole SD card. It needs the `QL.ROM` with its driver.
* Load MDV1, Load MDV2: microdrive images.
* Load OS ROM, Load Trump Card ROM, Load QSound ROM: other ROM files.
* Hardware:
    * CPU Speed: the one of the QL, 16 MHz or 21 MHz.
    * RAM: 896K, 640K, 128K, or 4096K with the Gold Card, that has no floppy drives.
    * Trump Card: Off removes it, for the programs that need a QL without expansions.
    * OS Card (CP/M): On for CP/M-68K, Off for the rest.
    * QSound: Off removes the card.
    * QSound Clock: 750 kHz as in the card, or 2 MHz as in the QSound2.
    * QSound Stereo: Mono as in the card, ABC or ACB.
    * Protect Floppies: nothing can be written to them.
    * MDV Direction: Reverse for the images with the sectors in the opposite order.
    * Eject MDV1 and MDV2.
* Video: PAL or NTSC, and scanlines.

The changes of RAM, Trump Card, OS Card and QSound need a `Reset`.

# Floppy disks
The images are of 720 KB, without a header (IMG, FLP, DSK). Programs can write to them.

* With a disk in FLP1 at the start, the Trump Card gives the floppy drives the names of the microdrives, to start from it:
  `DIR mdv1_` shows its files, and `DIR flp1_` says `not found`. `FLP_USE flp` changes the names back.
* If the disk is mounted later, `DIR flp1_`.

For a new disk, make a copy of `BLANK720.IMG`, mount it and type `FORMAT flp1_name`.

# Microdrives
The images are MDV files of 174,930 bytes. Choose one with `Load MDV1`, and then `Reset` and F1 to start it. It can take
more than 10 seconds to show something, as in the real QL.

The `QL.ROM` with the QL-SD driver starts from the SD card and not from the microdrive: type `LRUN mdv1_boot`.

# QSound
With `QL.R06`, the BASIC has `BELL`, `EXPLODE`, `SHOOT` and `PLAY`. The card takes the place of the last 256 KB of RAM,
so there are 640 KB.

For the demos made for a QL without expansions: a JS ROM, RAM in 128K, Trump Card in Off and CPU Speed in QL.

# CP/M-68K
For [QL_CPM68K](https://github.com/alvaroalea/QL_CPM68K), of Álvaro Alea: RAM in 896K, OS Card in On and QSound in Off.
Mount `cpm68k_boot.img` in FLP1 and `Reset`.

# LEDs
* LED 0: on, and off while a file loads.
* LED 1: microdrives, floppy drives and SD card.

# Changelog
* 0.3: new core, with floppy drives, QSound, more RAM and faster CPU speeds. The options of the OSD go back to their
  default values.
* 0.2: microdrive fixes by Álvaro Alea.
* 0.1: first version.
