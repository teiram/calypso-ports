.org $c000
DBG=$de00
start: sei
 ldx #$ff
 txs
 cld
 lda #7
 sta $dd00
 lda #$3f
 sta $dd02
 jsr $fd15
 lda #0
 sta $90
 sta $98
 sta $93
 sta $9d
 sta $99
 lda #3
 sta $9a
 lda #$ff
 sta $91
 lda #8
 jsr doload        ; T1 LOAD"TEST",8,1
 ldx #<n2
 ldy #>n2
 lda #4
 jsr $ffbd
 lda #1
 sta DBG+3
 lda #1
 ldx #8
 ldy #1
 jsr $ffba
 lda #0
 jsr $ffd5         ; T2 file not found
 jsr rep
 lda #9
 jsr doload        ; T3 device not present
 lda #3            ; T4 SAVE"OUT",8
 ldx #<n4
 ldy #>n4
 jsr $ffbd
 lda #1
 ldx #8
 ldy #1
 jsr $ffba
 lda #0
 sta $fb
 lda #$20
 sta $fc
 lda #$fb
 ldx #$2c
 ldy #$21
 jsr $ffd8
 jsr rep
 lda #0            ; T5 error channel
 jsr $ffbd
 lda #15
 ldx #8
 ldy #15
 jsr $ffba
 jsr $ffc0
 ldx #15
 jsr $ffc6
er: jsr $ffcf
 sta DBG+4
 lda $90
 beq er
 jsr $ffcc
 lda #15
 jsr $ffc3
 clc
 jsr rep
 lda #4            ; T6 byte by byte, TALK and UNTALK for each 3
 ldx #<n1
 ldy #>n1
 jsr $ffbd
 lda #2
 ldx #8
 ldy #2
 jsr $ffba
 jsr $ffc0
 lda #20
 sta $fd
ge: ldx #2
 jsr $ffc6
 jsr $ffcf
 sta DBG+5
 jsr $ffcf
 sta DBG+5
 jsr $ffcf
 sta DBG+5
 jsr $ffcc
 dec $fd
 bne ge
 lda #2
 jsr $ffc3
 clc
 jsr rep

 lda #1            ; T7 LOAD"$",8 at $0801
 ldx #<nd
 ldy #>nd
 jsr $ffbd
 lda #1
 ldx #8
 ldy #0
 jsr $ffba
 lda #0
 ldx #$01
 ldy #$08
 jsr $ffd5
 jsr rep
 lda #0            ; T8 OPEN15 OPEN5,8,5,"#" U1 and 256 bytes
 jsr $ffbd
 lda #15
 ldx #8
 ldy #15
 jsr $ffba
 jsr $ffc0
 lda #1
 ldx #<nh
 ldy #>nh
 jsr $ffbd
 lda #5
 ldx #8
 ldy #5
 jsr $ffba
 jsr $ffc0
 ldx #15
 jsr $ffc9
 ldy #0
u1: lda nu,y
 beq u2
 jsr $ffd2
 iny
 bne u1
u2: jsr $ffcc
 ldx #5
 jsr $ffc6
 ldy #0
u3: sty $fe
 jsr $ffcf
 ldy $fe
 sta $4000,y
 iny
 bne u3
 jsr $ffcc
 clc
 jsr rep
 sta DBG+7
h: jmp h
nd: .byte "$"
nh: .byte "#"
nu: .byte "U1 5 0 18 0",13,0
doload: pha
 lda #4
 ldx #<n1
 ldy #>n1
 jsr $ffbd
 pla
 tax
 lda #1
 ldy #1
 jsr $ffba
 lda #0
 jsr $ffd5
rep: php
 sta DBG
 stx DBG+1
 sty DBG+2
 pla
 sta DBG+6
 lda $90
 sta DBG+8
 lda #0
 sta $90
 rts
n1: .byte "TEST"
n2: .byte "NOPE"
n4: .byte "OUT"
