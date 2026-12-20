; Test of VERA and the SDRAM on the board: checks the memories and shows two layers of
; tiles and 128 sprites while it goes on checking them.
; LEDs 7-1: step, or $7F blinking if the low RAM does not work

.setcpu "65C02"

ADDR_L  = $9F20
ADDR_M  = $9F21
ADDR_H  = $9F22
DATA0   = $9F23
DATA1   = $9F24
CTRL    = $9F25
IEN     = $9F26
ISR     = $9F27
VIDEO   = $9F29
HSCALE  = $9F2A
VSCALE  = $9F2B
BORDER  = $9F2C
L0_CFG  = $9F2D
L0_MAP  = $9F2E
L0_TILE = $9F2F
L0_HL   = $9F30
L0_HH   = $9F31
L0_VL   = $9F32
L0_VH   = $9F33
L1_CFG  = $9F34
L1_MAP  = $9F35
L1_TILE = $9F36
L1_HL   = $9F37
LEDS    = $9F60                 ; only in this test. Reads the overflow of the VERA queue

RAMBANK = $00
.ifdef SHORT                    ; for the simulation
LOWEND  = $08
VIDEND  = $06
.else
LOWEND  = $9F
VIDEND  = $F9
.endif
BANKS   = 0                     ; 256

.zeropage
        .res 2                  ; the bank registers
ptr:    .res 2
rnd:    .res 1
seed:   .res 1
tmp:    .res 1
tmp2:   .res 1
errlow: .res 2
errvid: .res 2
errbnk: .res 2
pass:   .res 2                  ; complete passes of the banked RAM
bank:   .res 1
phase:  .res 1                  ; 0 writes the banks, 1 checks them
page:   .res 1
vpage:  .res 1
vphase: .res 1
vseed:  .res 1
vpass:  .res 2
frames: .res 2
scroll: .res 2
slow:   .res 1                  ; frames that the sprites did not get ready in time

.segment "RAMDATA"
sx_l:   .res 128
sx_h:   .res 128
sy_l:   .res 128
sdx:    .res 128
sdy:    .res 128

.macro vaddr address, step
        lda #<(address)
        sta ADDR_L
        lda #>(address)
        sta ADDR_M
        lda #(^(address) | (step << 4))
        sta ADDR_H
.endmacro

; Next random number in A, keeps X and Y
.macro next
        lsr
        bcc *+4
        eor #$B8
.endmacro

.code
reset:  sei
        cld
        ldx #$FF
        txs
        stz CTRL
        stz IEN
        stz VIDEO
        lda #1
        sta LEDS

        ; The first page of RAM, only with registers
        ldx #0
@w:     txa
        eor #$5A
        sta $0200,x
        inx
        bne @w
@r:     txa
        eor #$5A
        cmp $0200,x
        bne badram
        inx
        bne @r
        bra ramok

badram: lda #$7F
@on:    sta LEDS
        ldx #0
        ldy #0
@d:     inx
        bne @d
        iny
        bne @d
        eor #$7F
        bra @on

ramok:  ldx #2
@z:     stz 0,x
        inx
        bne @z

; Low RAM, from $0200 to $9EFF. The random numbers start with the page and the seed
        lda #2
        sta LEDS
        lda #$31
        sta seed
@again: stz ptr
        lda #2
        sta ptr+1
@pw:    jsr start
        ldy #0
@bw:    next
        sta (ptr),y
        iny
        bne @bw
        inc ptr+1
        ldx ptr+1
        cpx #LOWEND
        bne @pw
        lda #2
        sta ptr+1
@pr:    jsr start
        ldy #0
@br:    next
        cmp (ptr),y
        beq @ok
        pha
        inc errlow
        bne @nc
        inc errlow+1
@nc:    pla
@ok:    iny
        bne @br
        inc ptr+1
        ldx ptr+1
        cpx #LOWEND
        bne @pr
        lda seed
        eor #$FF
        sta seed
        cmp #$31
        bne @again

; Video memory, from $00000 to $1F8FF
        lda #4
        sta LEDS
        lda #$47
        sta seed
@vag:   vaddr $00000, 1
        stz tmp2
        stz tmp
@vw:    lda tmp
        sta ptr+1
        jsr start
        eor tmp2
        ldy #0
        jsr nozero
@vwb:   next
        sta DATA0
        iny
        bne @vwb
        jsr nextvp
        bne @vw
        vaddr $00000, 1
        stz tmp2
        stz tmp
@vr:    lda tmp
        sta ptr+1
        jsr start
        eor tmp2
        ldy #0
        jsr nozero
@vrb:   next
        cmp DATA0
        beq @vok
        inc errvid
        bne @vok
        inc errvid+1
@vok:   iny
        bne @vrb
        jsr nextvp
        bne @vr
        lda seed
        eor #$FF
        sta seed
        cmp #$47
        bne @vag

        lda #8
        sta LEDS
        jsr picture
        lda #16
        sta LEDS

; For each frame: sprites, scroll, numbers, and checks the memories the rest of the time
main:   lda #1
        sta ISR
@loop:  jsr chunk
        lda ISR
        and #1
        beq @loop
        sta ISR
        inc frames
        bne @f
        inc frames+1
@f:     jsr scrolls
        jsr showspr
        lda ISR                 ; it has to be ready before the next frame
        and #1
        beq @in
        inc slow
@in:    jsr moves
        jsr numbers
        lda frames
        lsr
        lsr
        lsr
        lsr
        and #1
        ora #16
        ldx errlow
        bne @bad
        ldx errlow+1
        bne @bad
        ldx errvid
        bne @bad
        ldx errvid+1
        bne @bad
        ldx errbnk
        bne @bad
        ldx errbnk+1
        beq @led
@bad:   ora #64
@led:   sta LEDS
        bra @loop

; A = first random number for the page in ptr+1
start:  lda ptr+1
        asl
        adc ptr+1
        eor seed
nozero: bne @x
        lda #$55
@x:     rts

; Next page of the video memory in tmp2:tmp, Z at $1F900
nextvp: inc tmp
        bne @n
        inc tmp2
@n:
.ifndef SHORT
        lda tmp2
        beq @go
.endif
        lda tmp
        cmp #VIDEND
        rts
@go:    lda #1
        rts

; Checks in pieces of 256 bytes: the 256 banks of RAM and a part of the video memory
chunk:  lda frames
        and #1
        beq @banks
        jmp vchunk
@banks: lda bank
        sta RAMBANK
        stz ptr
        lda page
        ora #$A0
        sta ptr+1
        lda bank
        eor pass
        eor #$C3
        sta seed
        jsr start
        ldy #0
        ldx phase
        bne @check
@w:     next
        sta (ptr),y
        iny
        bne @w
        bra @next
@check: next
        cmp (ptr),y
        beq @ok
        inc errbnk
        bne @ok
        inc errbnk+1
@ok:    iny
        bne @check
@next:  inc page
        lda page
        cmp #32
        bne @x
        stz page
        inc bank
        lda bank
        cmp #BANKS
        bne @x
        lda phase
        eor #1
        sta phase
        bne @x
        inc pass
        bne @x
        inc pass+1
@x:     rts

; $10000 to $17FFF, that the picture does not use
vchunk: stz ADDR_L
        lda vpage
        sta ADDR_M
        lda #$11
        sta ADDR_H
        lda vpage
        sta ptr+1
        lda vseed
        sta seed
        jsr start
        ldy #0
        ldx vphase
        bne @check
@w:     next
        sta DATA0
        iny
        bne @w
        bra @next
@check: next
        cmp DATA0
        beq @ok
        inc errvid
        bne @ok
        inc errvid+1
@ok:    iny
        bne @check
@next:  inc vpage
        bpl @x
        stz vpage
        lda vphase
        eor #1
        sta vphase
        bne @x
        inc vseed
        inc vpass
        bne @x
        inc vpass+1
@x:     rts

scrolls: inc scroll
        bne @n
        inc scroll+1
@n:     lda scroll
        sta L0_HL
        lda scroll+1
        and #15
        sta L0_HH
        lda scroll
        lsr
        sta L0_VL
        rts

; The attributes of the 128 sprites
showspr: vaddr $1FC00, 1
        ldx #0
@s:     lda #<($C000 >> 5)
        sta DATA0
        lda #(>($C000 >> 5) | $80)
        sta DATA0
        lda sx_l,x
        sta DATA0
        lda sx_h,x
        sta DATA0
        lda sy_l,x
        sta DATA0
        stz DATA0
        lda #$0C
        sta DATA0
        lda #$A0                ; 32 x 32
        sta DATA0
        inx
        bpl @s
        rts

; They bounce in the borders
moves:  ldx #0
@m:     lda sdx,x
        bmi @left
        clc
        adc sx_l,x
        sta sx_l,x
        bcc @rc
        inc sx_h,x
@rc:    lda sx_h,x
        cmp #2
        bne @y
        lda sx_l,x
        cmp #<(640 - 32)
        bcc @y
        bra @turnx
@left:  clc
        adc sx_l,x
        sta sx_l,x
        bcs @y
        dec sx_h,x
        bpl @y
        stz sx_l,x
        stz sx_h,x
@turnx: lda sdx,x
        eor #$FF
        inc
        sta sdx,x
@y:     lda sy_l,x
        clc
        adc sdy,x
        sta sy_l,x
        cmp #208
        bcc @yn
        lda sdy,x
        bmi @ytop
        eor #$FF
        inc
        sta sdy,x
        lda #207
        sta sy_l,x
        bra @yn
@ytop:  eor #$FF
        inc
        sta sdy,x
        stz sy_l,x
@yn:    inx
        bpl @m
        rts

; Text. ptr = string with a zero at the end, X = column, Y = row
puts:   jsr gotoxy
        ldy #0
@c:     lda (ptr),y
        beq @x
        sta DATA0
        lda #$61                ; white on blue
        sta DATA0
        iny
        bra @c
@x:     rts

gotoxy: txa
        asl
        sta ADDR_L
        tya
        clc
        adc #$B0
        sta ADDR_M
        lda #$11
        sta ADDR_H
        rts

hex:    pha
        lsr
        lsr
        lsr
        lsr
        jsr digit
        pla
        and #15
digit:  cmp #10
        bcc @n
        adc #6
@n:     adc #'0'
        sta DATA0
        lda #$61
        sta DATA0
        rts

.macro number row, value
        ldx #32
        ldy #row
        jsr gotoxy
        lda value+1
        jsr hex
        lda value
        jsr hex
.endmacro

numbers: number 4, errlow
        number 5, errvid
        number 6, errbnk
        number 7, pass
        number 8, vpass
        number 9, frames
        lda LEDS
        sta tmp2
        lda slow
        sta tmp
        number 10, tmp
        rts

.macro text row, string
        .local where, over
        ldx #2
        ldy #row
        lda #<where
        sta ptr
        lda #>where
        sta ptr+1
        jsr puts
        bra over
where:  .asciiz string
over:
.endmacro

picture:
        ; Letters in $1F000, from the space
        vaddr $1F000, 1
        ldx #0
@z:     stz DATA0
        inx
        bne @z
        lda #<font
        sta ptr
        lda #>font
        sta ptr+1
        ldx #3
        ldy #0
@f:     lda (ptr),y
        sta DATA0
        iny
        bne @f
        inc ptr+1
        dex
        bne @f

        ; Map of the text in $1B000, 128 x 64, empty
        vaddr $1B000, 1
        ldx #32
        ldy #0
@t:     lda #' '
        sta DATA0
        lda #1
        sta DATA0
        iny
        bne @t
        dex
        bne @t

        ; 256 tiles of 256 colors in $00000: tile + x + y
        vaddr $00000, 1
        stz tmp
@tile:  ldx #0
@ty:    ldy #8
        txa
        clc
        adc tmp
@tx:    sta DATA0
        inc
        dey
        bne @tx
        inx
        cpx #8
        bne @ty
        inc tmp
        bne @tile

        ; Their map in $04000, 128 x 64: 8 * (column + row)
        vaddr $04000, 1
        stz tmp
@my:    ldx #0
@mx:    txa
        clc
        adc tmp
        asl
        asl
        asl
        sta DATA0
        stz DATA0
        inx
        bpl @mx
        inc tmp
        lda tmp
        cmp #64
        bne @my

        ; Image of the sprites in $0C000
        vaddr $0C000, 1
        lda #<ball
        sta ptr
        lda #>ball
        sta ptr+1
        ldx #4
        ldy #0
@b:     lda (ptr),y
        sta DATA0
        iny
        bne @b
        inc ptr+1
        dex
        bne @b

        ; Places and speeds
        lda #$9D
        ldx #0
@s:     next
        pha
        stx tmp
        eor tmp
        sta sx_l,x
        pla
        next
        pha
        and #1
        sta sx_h,x
        pla
        next
        pha
        eor tmp
        and #127
        sta sy_l,x
        pla
        next
        pha
        and #3
        inc
        sta sdx,x
        pla
        next
        pha
        and #1
        inc
        bit sx_l,x
        bpl @p
        eor #$FF
        inc
@p:     sta sdy,x
        pla
        inx
        bpl @s

        text 2, " VERA + SDRAM TEST                  "
        text 4, " LOW RAM ERRORS ............. 0000 "
        text 5, " VIDEO RAM ERRORS ........... 0000 "
        text 6, " BANKED RAM ERRORS .......... 0000 "
        text 7, " BANKED RAM PASSES, 2 MB .... 0000 "
        text 8, " VIDEO RAM PASSES, 32 KB .... 0000 "
        text 9, " FRAMES ..................... 0000 "
        text 10," QUEUE / LATE FRAMES ........ 0000 "

        lda #$63                ; 128 x 64, 256 colors
        sta L0_CFG
        lda #($04000 >> 9)
        sta L0_MAP
        stz L0_TILE
        lda #$60                ; 128 x 64, 2 colors
        sta L1_CFG
        lda #($1B000 >> 9)
        sta L1_MAP
        lda #(($1F000 >> 9) & $FC)
        sta L1_TILE
        stz L1_HL
        lda #128
        sta HSCALE
        sta VSCALE
        stz BORDER
        jsr showspr
        lda #$71                ; sprites, both layers, VGA
        sta VIDEO
        rts

nmi:
irq:    rti

.rodata
.include "data.inc"

.segment "VECTORS"
        .word nmi, reset, irq
