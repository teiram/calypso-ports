;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Addresses and sizes
ccp:            equ     $B7F0           ; CCP base address
bdos:           equ     $E000           ; BDOS entry point
bios:           equ     $F800           ; BIOS address
cdisk:          equ     $0004           ; address of current disk number 0=a,... l5=p
iobyte:         equ     $0003           ; CP/M I/O byte
disks:          equ     2               ; number of disks in the system
ccpsize:        equ     2057            ; CCP size
bdossize:       equ     3578            ; BDOS size
biossize:       equ     1955            ; Size of BIOS (section in RAM) in bytes.
bdosjump        equ     $BFF6           ; Jump to BDOS from below the ROM
sectsize:       equ     128             ; CP/M record
tracksects:     equ     40              ; Records per track, 10 sectors of 512 bytes
hostsize:       equ     512             ; Sector of the disk
hostsects:      equ     10              ; Sectors per track

; System in the first two tracks: CCP, BDOS, BIOS and disk code, one after the other
ccpfile:        equ     2176
bdosfile:       equ     3584
biosfile:       equ     2048
diskfile:       equ     1024
sysfile:        equ     ccpfile + bdosfile + biosfile + diskfile

; Free part of the video bank, behind the screen
ccpcopy:        equ     $9000           ; CCP for the warm boots
diskcode:       equ     $9880           ; Disk code
hostbuf:        equ     $9C80           ; Sector buffer
diskstack:      equ     $9F00           ; Stack of the disk code
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Video data
scraddr         equ     $8000             ; Video RAM start address
cols            equ     80                 ; CRT columns
rows            equ     25                 ; CRT rows
scanline        equ     128                ; Scanline size
scrsize         equ     scanline * rows    ; Video RAM size

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; CP/M cartridge I/O Ports
rammode     equ     0
border      equ     1
beep        equ     6
fdc_cmd     equ     $10                 ; WD1793, command and status
fdc_track   equ     $11
fdc_sector  equ     $12
fdc_data    equ     $13
drvsel      equ     $14                 ; Write: 0 drive, 1 side. Read: 0 disk in A, 1 disk in B
getkey      equ     8
cpmmode     equ     $fd
kbdport     equ     $ff
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Character codes
;
cntrl_c	    equ	$03         ; control-c
cntrl_e	    equ	$05         ; control-e
bell        equ $07         ; control-g
bs          equ	$08         ; backspace
tab         equ	$09         ; tab
lf          equ	$0A         ; line feed
ff          equ	$0C         ; form feed
cr          equ	$0D         ; carriage return
cntrl_p	    equ	$10         ; control-p
cntrl_r	    equ	$12         ; control-r
cntrl_s	    equ	$13         ; control-s
cntrl_u     equ	$15         ; control-u
cntrl_x	    equ	$18         ; control-x
cntrl_z	    equ	$1A         ; control-z (end-of-file mark)
esc         equ $1B         ; ESC code
del         equ	7FH         ; rubout
space       equ ' '         ; Space
cursorc     equ '_'         ; Cursor character
