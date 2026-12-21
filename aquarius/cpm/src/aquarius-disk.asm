;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Aquarius CP/M, disk code and part of the terminal
;
; Runs in the video bank, called from the BIOS (diskcall). The disks have sectors
; of 512 bytes and CP/M wants records of 128, so there is a buffer with one sector:
; the writes wait there until another sector is needed, but the ones of the
; directory go to the disk at once.
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
    include "constants.asm"
    include "../build/aquarius-bios.exp"

    output "aquarius-disk.bin"
    org diskcode

; Entries, see disk-entry.asm
    jp e_read
    jp e_write
    jp e_login
    jp e_wboot
    jp delete_char
    jp insert_char

; Record of the BIOS to or from the memory. A: 0 right, 1 error
e_read:
    call get_sector
    ret nz
    call record
    call buf_to_mem
    xor a
    ret

e_write:
    ld a, c                                     ; 1: directory, write it now
    ld (write_type), a
    call get_sector
    ret nz
    call record
    call mem_to_buf
    ld a, 1
    ld (pending), a
    ld a, (write_type)
    dec a
    jr z, flush
    xor a
    ret

; A drive is selected for the first time, or after a reset of the disks
e_login:
    call flush
    ld a, $FF
    ld (buf_disk), a
    ret

; Warm boot: write what is pending, CCP back to its place
e_wboot:
    call flush
    ld a, $FF
    ld (buf_disk), a
    ld hl, ccpcopy
    ld de, ccp
    ld bc, ccpsize
    ldir
    ret

; HL: address of the record in the buffer, DE: memory, B: size
record:
    ld a, (sector)
    and 3
    ld h, a
    ld l, 0
    srl h
    rr l
    ld de, hostbuf
    add hl, de
    ld de, (dmaad)
    ld b, sectsize
    ret

; Sector of the record in the buffer. Z: right, NZ: error, A = 1
get_sector:
    ld a, (sector)
    srl a
    srl a
    inc a                                       ; 4 records per sector, numbers from 1
    ld c, a
    ld hl, buf_disk
    ld a, (disk)
    cp (hl)
    jr nz, .other
    inc hl
    ld a, (track)
    cp (hl)
    jr nz, .other
    inc hl
    ld a, c
    cp (hl)
    ret z                                       ; Already there
.other:
    push bc
    call flush
    pop bc
    ret nz
    ld a, (track)
    ld (buf_track), a
    ld a, c
    ld (buf_sector), a
    ld a, (disk)
    ld (buf_disk), a
    ld a, $80                                   ; Read sector
    call transfer
    ret z
    ld a, $FF                                   ; Nothing useful in the buffer
    ld (buf_disk), a
    jr error

; Writes the buffer if it has changes. Z: right, NZ: error, A = 1
flush:
    ld a, (pending)
    or a
    ret z
    xor a
    ld (pending), a
    ld a, $A0                                   ; Write sector
    call transfer
    ret z
    ld a, $FF
    ld (buf_disk), a
error:
    ld a, 1
    or a
    ret

; Command in A (read or write) for the sector of the buffer. Z: right
transfer:
    ld (command), a
    ld a, 4
    ld (tries), a
.again:
    call position
    ld a, (buf_sector)
    out (fdc_sector), a
    ld hl, hostbuf
    ld a, (command)
    call send_command
    bit 5, a
    jr nz, .write
.read:
    in a, (fdc_cmd)
    rra                                         ; Busy
    jr nc, .end
    rra                                         ; DRQ
    jr nc, .read
    in a, (fdc_data)
    ld (hl), a
    inc hl
    jp .read
.write:
    in a, (fdc_cmd)
    rra
    jr nc, .end
    rra
    jr nc, .write
    ld a, (hl)
    out (fdc_data), a
    inc hl
    jp .write
.end:
    in a, (fdc_cmd)
    and $FC                                     ; Not ready, protected, fault, not found, CRC, lost data
    ret z
    ld a, $08                                   ; Restore and try again
    call send_command
    call wait_ready
    ld a, $FF
    call set_cylinder
    ld hl, tries
    dec (hl)
    jr nz, .again
    dec (hl)                                    ; NZ
    ret

; Drive, side and cylinder of the buffer
position:
    ld a, (buf_track)
    and 1
    add a, a
    ld b, a
    ld a, (buf_disk)
    or b
    out (drvsel), a
    call cylinder                               ; Each drive has its own
    ld a, (hl)
    inc a
    jr nz, .known
    ld a, $08                                   ; Restore the first time
    call send_command
    call wait_ready
    xor a
    call set_cylinder
.known:
    call cylinder
    ld a, (hl)
    out (fdc_track), a
    ld a, (buf_track)
    srl a
    cp (hl)
    ret z
    ld (hl), a
    out (fdc_data), a
    ld a, $18                                   ; Seek
    call send_command
wait_ready:
    in a, (fdc_cmd)
    rra
    jr c, wait_ready
    ret

set_cylinder:
    ld b, a
    call cylinder
    ld (hl), b
    ret

cylinder:
    ld hl, cylinders
    ld a, (buf_disk)
    or a
    ret z
    inc hl
    ret

; Keeps A
send_command:
    out (fdc_cmd), a
    ld b, 10                                    ; Time to become busy
.wait:
    djnz .wait
    ret

; Delete and insert characters, for the terminal. The BIOS has no room for them and
; the screen is in the same bank.
delete_char:                                    ; The rest of the line moves left
    ld a, (col)
.loop:
    cp cols - 1
    jr z, .last
    ld e, a                                     ; Destination
    inc a
    ld d, a                                     ; Source
    push af
    call copy_char
    pop af
    jr .loop
.last:
    jr blank_char

insert_char:                                    ; The rest of the line moves right
    push bc                                     ; C has the new char
    ld a, cols - 1
.loop:
    ld hl, col
    cp (hl)
    jr z, .end                                  ; The new char goes here
    ld e, a
    dec a
    ld d, a
    push af
    call copy_char
    pop af
    jr .loop
.end:
    pop bc
    ret

copy_char:                                      ; Column D to column E, with its attributes
    push de
    ld a, d
    call char_address
    ld c, (hl)
    ld a, e
    call char_address
    ld (hl), c
    pop de
    push de
    ld a, d
    call attr_address
    ld a, (hl)
    jr c, .low
    rrca
    rrca
    rrca
    rrca
.low:
    pop de
    ld c, a
    ld a, e
    jr set_attr

blank_char:                                     ; Column A
    push af
    call char_address
    ld (hl), space
    pop af
    ld c, 0
set_attr:                                       ; Attributes in the low half of C to column A
    call attr_address
    ld a, c
    ld b, $F0                                   ; Half to keep
    jr c, .low
    rlca
    rlca
    rlca
    rlca
    ld b, $0F
.low:
    ld c, a
    ld a, b
    cpl
    and c
    ld c, a
    ld a, (hl)
    and b
    or c
    ld (hl), a
    ret

row_address:                                    ; HL: address of the row. Keeps A
    push af
    ld a, (row)
    ld h, a
    ld l, 0
    srl h
    rr l
    set 7, h                                    ; scraddr
    pop af
    ret

char_address:                                   ; Column A, keeps DE and BC
    call row_address
    add a, l
    ld l, a
    ret

attr_address:                                   ; Column A. Carry: low half of the byte
    call row_address
    srl a
    push af
    cpl
    and $7F
    add a, l
    ld l, a
    pop af
    ret

buf_disk:   defb    $FF                         ; Sector in the buffer, in this order
buf_track:  defb    0
buf_sector: defb    0
pending:    defb    0
write_type: defb    0
command:    defb    0
tries:      defb    0
cylinders:  defb    $FF, $FF

    ASSERT $ <= diskcode + diskfile
    BLOCK diskcode + diskfile - $
