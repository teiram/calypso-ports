# CP/M for the Aquarius. The .hex files are in the repository, make is only needed after changes.

SJASMPLUS = sjasmplus
SJASMPLUSARGS = --syntax=abfw -Wno-rdlow
PARTS = build/cpm22-ccp.bin build/cpm22-bdos.bin build/aquarius-bios.bin build/aquarius-disk.bin

all: boot.hex font.hex build/boottracks.bin

build/%.bin: src/%.asm src/constants.asm src/cpm22-constants.asm src/disk-entry.asm
	@mkdir -p build
	cd build && $(SJASMPLUS) $(SJASMPLUSARGS) -I../src ../$< --lst=$*.lst --sym=$*.sym --exp=$*.exp

# It uses variables of the BIOS
build/aquarius-disk.bin: build/aquarius-bios.bin

# CCP, BDOS, BIOS and disk code for the first two tracks of the disks
build/boottracks.bin: $(PARTS)
	cat $(PARTS) /dev/zero | head -c 10240 > $@

# Boot ROM at E000, 2 KB
boot.hex: build/loader.bin
	cat $< /dev/zero | head -c 2048 | od -An -v -tx1 -w16 > $@

font.hex: resources/font-cpm
	od -An -v -tx1 -w16 $< > $@

clean:
	rm -rf build

.PHONY: all clean
