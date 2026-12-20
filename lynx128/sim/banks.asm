; Writes to all the mixes of banks and reads them again. What is read moves the
; pointers, so any difference shows in the address bus
        org 0
        di
        ld sp,$9000
        ld a,$20                ; CPU access to the video memory
        ld bc,$ff80
        out (c),a
        ld a,$40                ; write banks 1 and 2, read the ROM and bank 1
        ld bc,$ff82
        out (c),a
        ld hl,0                 ; the program also in bank 2, that hides the ROM
        ld de,0
        ld bc,$0100
        ldir
        ld ix,$6000
loop:   ld a,i                  ; mix of banks, the ROM stays
        inc a
        ld i,a
        ld e,a
        and $f7
        ld bc,$ff82
        out (c),a
        ld sp,$9000             ; some mixes read $FF, the pointers stay in $60-$7F
        push ix
        pop hl
        ld a,h
        and $1f
        or $60
        ld h,a
        ld (hl),e
        inc hl
        ld (hl),c
        inc hl
        ld (hl),$5a
        inc (hl)
        dec hl
        add a,(hl)
        set 3,(hl)
        add a,(hl)
        ld (ix+5),a
        ld ($a000),hl
        ld hl,($a000)
        push hl
        push de
        push bc
        ex (sp),hl
        pop bc
        pop de
        pop hl
        push de
        ld d,(ix+5)
        ld a,(hl)
        add a,d
        ld l,a
        ld h,$70
        ld d,$80
        ld bc,12
        ldir
        pop de
        ld a,(hl)
        add a,(ix+1)
        ld c,a
        ld b,0
        add ix,bc
        jp loop
