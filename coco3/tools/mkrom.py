#!/usr/bin/env python3
"""Build COCO3.ROM for the Calypso CoCo3 core.

COCO3.ROM is the 32K CoCo 3 ROM (Extended Color BASIC 2.0 + Super Extended BASIC,
MAME/VCC coco3.rom) followed by the 8K Disk Extended Color BASIC 1.1 ROM (disk11.rom).
They are the MiSTer core's boot0.rom and boot1.rom. The CRCs are checked.

usage: mkrom.py <folder with coco3.rom and disk11.rom> [output, default COCO3.ROM]
"""
import os
import sys
import zlib

ROMS = [
    ("coco3.rom", 32768, 0xB4C88D6C),
    ("disk11.rom", 8192, 0x0B9C5415),
]


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else "COCO3.ROM"
    data = b""
    for name, size, crc in ROMS:
        with open(os.path.join(src, name), "rb") as f:
            d = f.read()
        if len(d) != size or zlib.crc32(d) != crc:
            sys.exit(f"{name}: expected {size} bytes, CRC {crc:08x}; "
                     f"got {len(d)} bytes, CRC {zlib.crc32(d):08x}")
        data += d
    with open(out, "wb") as f:
        f.write(data)
    print(f"{out}: {len(data)} bytes")


if __name__ == "__main__":
    main()
