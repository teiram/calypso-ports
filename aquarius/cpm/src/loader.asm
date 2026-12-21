    output "loader.bin"

    include "constants.asm"
    org $E000
    ; Cartridge header
    db            $6f, $76, $65, $72
    db            $43, $9c, $4c, $b0
    db            $4b, $6c, $58, $64
    db            $e1, $a8, $d9, $70

cursor          equ     $7000
row             equ     $7002
col             equ     $7003
stack           equ     $8000
ramlocation     equ     $4000
sysbuffer       equ     $4800               ; The system before it goes to its place

    di                           ; Disable interrupts
    ld sp, stack                 ; Temporary stack
    ld hl, relocstart
    ld de, ramlocation
    ld bc, relocend - ramlocation
    ldir
    jp ramlocation

relocstart:
    org ramlocation
    ld hl, runningcpm
    ld de, $3078
.loopm:
    ld a, (hl)
    or a
    jr z, .endm
    ld (de), a
    inc de
    inc hl
    jr .loopm
.endm:
    ld a, 1
    out (rammode), a
    out (cpmmode), a
    call clear_screen            ; Clears the screen
    ld a, 24
    ld b, 0
    call set_cursor_pos
    ld hl, rulermsg
    call print_message

    ld a, 1
    ld b, 0
    call set_cursor_pos         ; Position
    ld hl, infomsg
    call print_message          ; Print info/version message

diskloader:
    ld a, 2
    ld b, 0
    call set_cursor_pos         ; Position
    in a, (drvsel)
    rra
    jr c, .loading              ; There is a disk in drive A
    ld hl, insertmsg
    call print_message
.nodisk:
    in a, (drvsel)
    rra
    jr nc, .nodisk
    ld a, 2
    call clear_line
    ld a, 2
    ld b, 0
    call set_cursor_pos
.loading:
    ld hl, loadmsg
    call print_message          ; Print loading message

    xor a
    out (drvsel), a             ; Drive A, side 0
    ld a, $08                   ; Restore
    call command
    call wait_ready

    ld hl, sysbuffer
    ld b, (sysfile + hostsize - 1) / hostsize
    ld c, 0                     ; Sector, both sides one after the other
.next:
    push bc
    ld a, c
    ld d, 0
    cp hostsects
    jr c, .side0
    sub hostsects
    ld d, 2
.side0:
    inc a
    out (fdc_sector), a
    ld a, d
    out (drvsel), a
    push hl
    ld a, $80                   ; Read sector
    call command
    call read_sector
    pop hl
    jr nz, .error
    ld de, hostsize
    add hl, de
    ld a, '.'
    call print_char             ; Print progress
    pop bc
    inc c
    djnz .next
    jr boot_cpm
.error:
    pop bc
    ld a, 3
    ld b, 0
    call set_cursor_pos
    ld hl, errormsg
    call print_message
.changed:                       ; Try again when the disk changes
    in a, (drvsel)
    rra
    jr c, .changed
    ld a, 3
    call clear_line
    jp diskloader

command:
    out (fdc_cmd), a
    ld b, 20                    ; Time to become busy
.wait:
    djnz .wait
    ret

wait_ready:
    in a, (fdc_cmd)
    rra
    jr c, wait_ready
    ret

read_sector:
    in a, (fdc_cmd)
    rra                         ; Busy
    jr nc, .done
    rra                         ; DRQ
    jr nc, read_sector
    in a, (fdc_data)
    ld (hl), a
    inc hl
    jp read_sector
.done:
    in a, (fdc_cmd)
    and $9C                     ; Not ready, not found, CRC, lost data
    ret

boot_cpm:
    ld a, 4
    ld b, 0
    call set_cursor_pos         ; Position
    ld hl, bootmsg
    call print_message          ; Print boot message
    ld hl, sysbuffer            ; Each part to its place
    ld de, ccpcopy
    ld bc, ccpfile
    ldir
    ld de, bdos
    ld bc, bdosfile
    ldir
    ld de, bios
    ld bc, biosfile
    ldir
    ld de, diskcode
    ld bc, diskfile
    ldir
    xor a
    out (rammode), a            ; Switch VRAM off and return to TPA area
    jp bios                     ; Jumps into BIOS BOOT routine

clear_screen:
    ld a, rows - 1
.clear_loop:
    push af
    call clear_line
    pop af 
    dec a
    jr nz, .clear_loop
reset_cursor:
    xor a
    ld (cursor), a
    ld (cursor + 1), a          ; Clear value in CURSOR (offset from screen start)
    ret

clear_line:
    ld hl, 0                    ; Clear offset
    ld h, a                     ; line to H
    srl h                       ; Shift to the right (each line has 128 bytes)
    rr l                        ; Get carry into L
    ld de, scraddr              ; Base address
    add hl, de                  ; HL holds now the row address
    ld (hl), space              ; Clear first char in line (space)
    ld d, h
    ld e, l                     ; DE <- HL
    inc de                      ; Increment destination
    ld bc, 79                   ; Chars to clear
    ldir                        ; Propagate space
    inc hl
    inc de
    ld (hl), 0                  ; Clear first attribute
    ld bc, 47                   ; Number of attributes to clear
    ldir                        ; Propagate zero attribute
    ret

;------------------------------------------------------
; Sets cursor position based on row and column
; Parameters
; a: Row to set        (between 0 and 24)
; b: Column to set     (between 0 and 79)
set_cursor_pos:
    ld (row), a
    ld a, b
    ld (col), a
_set_cursor_pos:
    ld hl, 0
    ld a, (row)
    ld h, a                                     ; Load into H
    srl h                                       ; Shift the lower bit into L (128 bytes per scanline)
    rr l                                        ; Load carry into L
    ld a, b                                     ; 1 byte per char in row
    ld a, (col)
    add a, l                                    ; Add to row offset
    ld l, a                                     ; Load into L
    ld (cursor), hl                             ; Store value in cursor position
    ret
; ---------------------------------------------------------------
; Prints on screen an hex dump of the memory pointed by HL
; Parameters
; HL: Address where to start printing
; DE: Number of bytes to print
hexdump:
    ld c, (hl)
    call print_hexchar
    inc hl 
    dec de
    ld a, d 
    or e 
    jr nz, hexdump 
    ret 

print_hexchar:
    ld a, c
    srl a
    srl a 
    srl a 
    srl a
    call print_nibble
    ld a, c 
    call print_nibble
    ld a, ' '
    call print_char
    ret

print_nibble:
    and $0F
    cp 10 
    jr c, less_than_ten
    add 'A' - $a
    jr to_print
less_than_ten:
    add '0'
to_print:
    call print_char
    ret

print_message:
loop_char:
    ld a, (hl)
    or a
    ret z
    call print_char
    inc hl
    jr loop_char
    ret

print_char:
    push bc
    push de
    push hl
    ld hl, (cursor)
    ld de, scraddr
    add hl, de
    ld (hl), a
    ld a, (col) 
    inc a
    cp cols
    jr z, .line_feed
    ld (col), a
    jr .update_cursor
.line_feed:
    ld a, (row)
    inc a
    cp rows
    jr z, .scroll_up
    ld (row), a
    jr .update_cursor
.scroll_up:
    ld hl, scraddr + scanline 
    ld de, scraddr 
    ld bc, scrsize - scanline
    ldir
    ld a, 24
    call clear_line
.update_cursor
    call _set_cursor_pos
    pop hl
    pop de
    pop bc
    ret

infomsg:
    defm "Aquarius Loader version 0.2", 0
insertmsg:
    defm "Insert a system disk in drive A", 0
errormsg:
    defm "Disk error, change the disk", 0
loadmsg:
    defm "Loading CP/M: ", 0
bootmsg:
    defm "Booting CP/M", 0
runningcpm:
    defm "Running CP/M on Screen #2", 0
rulermsg:
    defm "12345678901234567890123456789012345678901234567890123456789012345678901234567890", 0

relocend:

    ASSERT relocend <= sysbuffer
