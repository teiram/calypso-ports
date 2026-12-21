;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Aquarius  CP/M BIOS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
    include "constants.asm"
    include "disk-entry.asm"
DEBUG equ 0

    output "aquarius-bios.bin"
    org     bios
BBASE:
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;    BIOS jump table
;
    jp boot                                      ;cold start
wboote:
    jp wboot                                     ;warm start
    jp const                                     ;console status
    jp conin                                     ;console character in
    jp conout                                    ;console character out
    jp list                                      ;list character out
    jp punch                                     ;punch character out
    jp reader                                    ;reader character out
    jp home                                      ;move head to home position
    jp seldsk                                    ;select disk
    jp settrk                                    ;set track number
    jp setsec                                    ;set sector number
    jp setdma                                    ;set dma address
    jp read                                      ;read disk
    jp write                                     ;write disk
    jp listst                                    ;return list status
    jp sectran                                   ;sector translate

;    Fixed data tables for four-drive standard
;    IBM-compatible 8" disks (without sector translation)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; DISK PARAMETER HEADERS
; DPH Definition
; +------+------+------+------+--------+------+------+------+
; | XLT  | 0000 | 0000 | 0000 | DIRBUF | DPB  | CSV  | ALV  |
; +------+------+------+------+--------+------+------+------+
;   16B    16B    16B    16B    16B      16B    16B    16B
; XLT   Address of the logical-to-physical translation vector, 
;       if used for this particular drive, or the value 0000H 
;       if no sector translation takes place (that is, the physical 
;       and logical sector numbers are the same). Disk drives with 
;       identical sector skew factors share the same translate tables.
;
; 0000  Scratch pad values for use within the BDOS, initial value
;       is unimportant.
;
; DIRBUF Address of a 128-byte scratch pad area for directory operations
;        within BDOS. All DPHs address the same scratch pad area.
;
; DPB   Address of a disk parameter block for this drive. Drives withidentical disk
;       characteristics address the same disk parameter block.
;
; CSV   Address of a scratch pad area used for software check for changed disks.
;       This address is different for each DPH.
;
; The size of the area addressed by CSV is CKS bytes (see DPB below), 
; which is sufficient to hold the directory check information for this particular 
; drive. If CKS = (DRM + 1)/4, you must reserve (DRM + 1)/4 bytes for directory check use. 
; If CKS = 0, no storage is reserved.
;
; ALV   Address of a scratch pad area used by the BDOS to keep disk storage
;       allocation information. This address is different for each DPH.
;
; The size of the area addressed by ALV is determined by the maximum number of data blocks
; allowed for this particular disk and is computed as (DSM/8) + 1.
;;;; Disk Parameter header for disk 0
dpbase:
    defw    0000h, 0000h
    defw    0000h, 0000h
    defw    dirbf, dpblk
    defw    chk00, all00
;;;; Disk Parameter header for disk 1
    defw    0000h, 0000h
    defw    0000h, 0000h
    defw    dirbf, dpblk
    defw    chk01, all01

;;;; Disk parameter block for all disks.
; DPB Specs
; +-----+-----+-----+-----+-----+-----+-----+-----+-----+-----+
; | SPT | BSH | BLM | EXM | DSM | DRM | AL0 | AL1 | CKS | OFF |
; +-----+-----+-----+-----+-----+-----+-----+-----+-----+-----+
;   16B   8B    8B    8B    16B   16B   8B    8B    16B   16B
; SPT is the total number of sectors per track.
; BSH is the data allocation block shift factor, determined by the 
;   data block allocation size.
; BLM is the data allocation block mask (2[BSH-1]).
;       BLS         BSH     BLM
;       1,024       3       7
;       2,048       4       15
;       4,096       5       31
;       8,192       6       63
;       16,384      7       127
; EXM is the extent mask, determined by the data block allocation 
; size and the number of disk blocks.
; EXM values:
;       BLS         DSM<256     DSM>255
;       1,024       0           N/A
;       2,048       1           0
;       4,096       3           1
;       8,192       7           3
;       16,384      15          7
; DSM determines the total storage capacity of the disk drive.
; DRM determines the total number of directory entries that can be stored on this drive.
; AL0, AL1 determine reserved directory blocks.
; CKS is the size of the directory check vector.; 
; OFF is the number of reserved tracks at the beginning of the (logical) disk
dpblk:
    defw    tracksects                          ;SPT. 128 byte sectors per track (5 KB per track, one side)
    defm     4                                  ;BSH. Block shift factor (2K blocks)
    defm    15                                  ;BLM. Block mask (2K blocks)
    defm     1                                  ;EXM. One for 2K blocks and DSM < 256
    defw   194                                  ;DSM. Disk blocks - 1. 78 tracks of 5 KB
    defw   127                                  ;DRM. Directory entries - 1
    defm   192                                  ;AL0. 128 entries take 4096 bytes, two blocks
    defm     0                                  ;AL1
    defw    32                                  ;CKS. Check size, the disks can be changed
    defw     2                                  ;OFF. Reserved tracks

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; BOOT (function 0)
; This function is completely implementation-dependent 
; and should never be called from user code.
; We need it in RAM since it needs to write page 0
boot:
    ;Parameter initialization
    xor a                                       ;Clear A
    ld (cdisk), a                               ;Select disk zero
    ld hl, bssstart
    ld de, bssstart + 1
    ld bc, bssend - bssstart - 1
    ld (hl), a
    ldir                                        ;Clear BSS
    ld a, %00010100                             ;Sets IOByte to use PUNCH/READER device as our aux devices (PTP, PTR)
                                                ;MOST SIGNIFICANT	LEAST SIGNIFICANT
                                                ;LIST	PUNCH	READER	CONSOLE
                                                ;7	6	5	4	3	2	1	0
    ld (iobyte), a                              ;Sets iobyte
    ld a, 1
    out (rammode), a                            ; Bank VRAM in
    call cls                                    ;Clear screen
    xor a
    out (rammode), a                            ; Bank TPA in
    ld hl, bootmsg
    call echo                          ;Print BIOS Info message
;    ei                                          ;Enable interrupts
    jp wboot                                    ;Initialize and go to cp/m

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; WBOOT (function 1)
;
; Reloads the command processor. There is a copy of it in the video bank.
; Needs access to page 0, therefore located in RAM
;
wboot:                                          ;Write what is pending and take the CCP from its copy
    ld sp, $80                                  ;use space below buffer for stack
    ld hl, x_wboot
    call diskcall
gocpm:
    ld a, $c3                                   ; $C3 is JP 
    ld (0), a                                   ; For jump to wboot
    ld hl, wboote                               ; wboot entry point
    ld (1), hl                                  ; Set address field for jmp at 0

    ld (5), a                                   ; Entry point to BDOS
    ld hl, bdosjump                             ; BDOS entry point
    ld (6), hl                                  ; Address field of Jump at 5 to bdos

    ld bc, $80                                  ; Default DMA address is 80h
    call setdma

    ld a, (cdisk)                               ;Current user and disk
    ld c, a                                     ;For the ccp
    and $0F
    jr z, diskok
    in a, (drvsel)                              ;Without a disk in B go back to A, or the
    bit 1, a                                    ;error would repeat for ever
    jr nz, diskok
    ld a, c
    and $F0
    ld (cdisk), a
    ld c, a
diskok:
    jp ccp                                      ;Go to cp/m for further processing

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; CONST (function 2)
; Returns console status in A; 0 if no character is ready, 0FFh if one is.
;
const:
    ld a, (charb)                               ; Check first if we have got a char in a previous call
    or a                                        ; Zero means no char
    jr nz, char_ready                           ; If char ready return FF
    call read_kbd                               ; Otherwise try to get char using I/O
    ld (charb), a                               ; Load inch charb (will be zero if no char available)
    or a                                        ; return zero if no char
    ret z
char_ready:
    ld a, $ff                                   ; Return FF is a char is ready
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; CONIN (function 3)
; Wait until the keyboard is ready to provide a character, 
; and return it in A
;
conin:
    ld a, (charb)                               ;Try first with buffered
checkc:
    or a
    jr z, get_char                              ; If nothing buffered, try with I/O
    push af                                     ; If buffered already, return that one
    xor a
    ld (charb), a                               ; Clear the buffer
    pop af                                      ; Restore char
    ret                                         ; Return
get_char:
    call read_kbd                               ;get from IO
    jr z, get_char                              ;Loop until char ready
    ret

read_kbd:
    xor a
    ld (shift_flag), a
    ld (ctrl_flag), a
    ld hl, kbd_map
    ld d, 8                                     ; Rows to check
    ld c, kbdport                               ; Keyboard port
.process_row:
    ld b, (hl)                                  ; Address from table
    inc hl                                      ; List of keys
    in a, (c)                                   ; Read the row
    and $3f                                     ; 6 relevant bits
    ld e, 6                                     ; Keys per row
    rla
    rla
.scan_row:
    rla                                         ; Bit 7 to carry
    jr nc, .keyfound                            ; Bit is zero, key pressed
.resume_scan:
    inc hl                                      ; Next row entry
    inc hl                                      ; Two entries per code
    dec e                                       ; Decrement key loop counter
    jr nz, .scan_row                            ; Loop over row
    dec d                                       ; Decrement row
    jr nz, .process_row                         ; Process next row
    ld b, 0
    jr .decidekeypress
.keyfound:
    push af                                     ; Preserve the current in value
    ld a, (hl)                                  ; Load the detected key mapping (normal)
    cp 1                                        ; Is it a shift?
    jr nz, .test_ctrl                           ; If not check for control
    ld (shift_flag), a                          ; Set the shift flag if shift was pressed
    jr .restore_in                              ; Restore scan byte and keep scanning
.test_ctrl:
    cp 2                                        ; Is it a control
    jr nz, .normal_key                          ; If not proceed with normal key
    ld (ctrl_flag), a                           ; Set control flag if control was pressed
.restore_in
    pop af                                      ; Restore current in value
    jr .resume_scan                             ; keep scanning for more keys
.normal_key:
    pop af                                      ; Adjust stack
    ld b, (hl)                                  ; Put key into b
    ld a, (ctrl_flag)                           ; Load the control flag into a
    or a                                        ; Check if zeroed
    jr z, .isshifted                            ; If not, check for shift
    ld a, b                                     ; Put ASCII code into a
    and $1f                                     ; Convert to control code
    ld b, a                                     ; ASCII back to b
    jr .decidekeypress                          ; Now decide if key press 
.isshifted:
    ld a, (shift_flag)                          ; Load shift flag
    or a                                        ; Is shifted?
    jr z, .decidekeypress                       ; If not decide if a new keypress
    inc hl                                      ; If shifted, get the next ascii code in table
    ld b, (hl)                                  ; Load ASCII code into B
.decidekeypress:
    ld a, (lastkey)                             ; Load the last emitted key
    cp b                                        ; Compare with the current key
    jr z, .skipkey                              ; Skip the key if it is the same
    ld a, b                                     ; ASCII to A
    ld (lastkey), a                             ; Store new lastkey
    or a                                        ; Set flags
    ret
.skipkey:
    xor a                                       ; Clear A
    ret                                         ; Done


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; CONOUT (function 4)
; Write the character in C to the screen.
;
conout:
    push bc
    push de
    push hl
    ld (bdos_stack), sp                         ; Preserve user stack
    ld sp, bios_stack
    call vram_in                                ; bank VRAM in, hide cursor
    ld ix, vram_out                             ; Load the cleanup routine on ix
    push ix                                     ; Push IX to intercept the return of the routine
;    call punch                                  ; To debug Z19 escape handling on the serial port
    ld a, (esc_mode)                            ; Check first if we are in ESC mode
    or a
    jp nz, handle_esc_code                      ; Handle the escape code if so
    ld a, c                                     ; Load char to show into A to check special codes
    cp lf
    jr z, line_feed                             ; Line feed handling
    cp cr
    jp z, carriage_return                       ; Carriage return handling
    cp bs
    jp z, backspace                             ; Backspace handling
    cp del
    jp z, backspace 
    cp bell
    jp z, beeper
    cp esc
    jp z, enter_esc_mode                        ; Escape code handling

    call get_cursor_char_offset                 ; Calculate cursor offset in HL
    ld de, scraddr                              ; Screen address to DE
    add hl, de                                  ; Cursor address in HL
    ld a, (char_offs)                           ; Add offset for graphic mode chars
    add a, c                                    ; Add to char to show
    ld (hl), a                                  ; Update cursor with char to print

    ld a, (crt_status)                          ; Attributes to apply (high nibble)
    and $F0                                     ; Set mask to clear all existing attributes
    call apply_attributes_to_cursor
;;;; Update cursor position after printing
    ld a, (col)                                 ; Load current column
    cp cols - 1                                 ; Is this the last one?
    jr z, to_next_line                          ; Jump to next line if it is
    inc a                                       ; Otherwise increase column
    ld (col), a                                 ; And store it back
    ret

to_next_line:
    xor a
    ld (col), a                                 ; Reset column 
line_feed:
    ld a, (row)                                 ; Load row
    cp rows - 2                                 ; Is this the last one
    jp z, scroll_up                             ; In such case, scroll the screen up, stay on the last row
    inc a                                       ; Otherwise increase row
    ld (row), a                                 ; Store it back
    ret

;;;; Backspace handling
backspace:
    ld a, (col)                                 ; Load current column
    or a
    jr z, .line_up                              ; If we are on the first column, we need to move to the previous line
    dec a                                       ; Otherwise decrease column
    ld (col), a                                 ; Store it back
    ret                                         ; Done
;;;; Moving to the previous line
.line_up:
    ld a, (row)                                 ; Load current row
    or a 
    ret z                                       ; If it's the first one, we cannot move up. Return
    dec a                                       ; Otherwise we move to the las column on the previous line
    ld (row), a                                 ; Store row = row - 1
    ld a, cols - 1
    ld (col), a                                 ; Store on col the last column value
    ret

beeper:
    out (beep), a                               ; Value doesn´t matter
    ret

carriage_return:
    xor a
    ld (col), a                                 ; Clear current column (zero)
    ret

enter_esc_mode:
    ld a, 1                                     ; In escape mode
    ld (esc_mode), a                            ; Store value
    ret

handle_escy_row: 
    ld a, c                                     ; Value to A
    sub space                                   ; Substract $20 (we start on  row 0)
    cp rows - 1
    jr nc, .handle_25th_line
    ld (row), a                                 ; To column value
    jr .exit
.handle_25th_line:
    ld a, (crt_status)                          ; Load crt_status into A
    and $04                                     ; Check if 25th line is enabled
    jr z, .exit                                 ; If not, don't update the row
    ld a, rows - 1                              ; Load the last row value in a
    ld (row), a                                 ; Set the row
.exit:
    ld a, 3
    ld (esc_mode), a                            ; Prepare to get the column
    ret

handle_escy_col:
    ld a, c                                     ; Value to A
    sub space                                   ; Substract $20 (we start on column 0)
    ld (col), a                                 ; To row value
    call exit_esc_mode
    ret

handle_set_terminal_code:                       ; We only support cursor hide/show commands
    ld a, c
    cp '1'
    jr z, .set_enable_25th_line
    cp '4'                                      ; Block cursor code
    jr z, .set_block_cursor 
    cp '5'                                      ; Disable cursor code
    jr z, .set_cursor_off
    jr .exit
.set_enable_25th_line
    ld a, (crt_status)                          ; Load CRT status
    or $04                                      ; Set bit 2 (enable 25th line)
    ld (crt_status), a                          ; Update CRT status
    jr .exit                                    ; Finish
.set_block_cursor:
    ld a, (crt_status)                          ; Load CRT status
    or $02                                      ; Set bit 1 (block cursor)
    ld (crt_status), a                          ; Update CRT status
    jr .exit                                    ; Finish
.set_cursor_off
    ld a, (crt_status)                          ; Load CRT status
    or $01                                      ; Set bit 0 (cursor off)
    ld (crt_status), a                          ; Update CRT status
.exit
    jp exit_esc_mode

handle_reset_terminal_code:                     ; We only support cursor hide/show commands
    ld a, c                                     ; Transfer code to A
    cp '1'
    jr z, .reset_enable_25th_line
    cp '4'                                      ; Reset Block cursor code
    jr z, .reset_block_cursor
    cp '5'                                      ; Reset disable cursor code
    jr z, .reset_cursor_off
    jr .exit                                   ; If no match finish (unsupperted)
.reset_enable_25th_line:
    ld a, (crt_status)                          ; Load CRT status
    and $fb                                     ; Reset bit 2 (enable 25th line)
    ld (crt_status), a                          ; Update CRT status
    ld a, rows - 1                              ; Last line to A
    call clear_line                             ; Clear special line 25 on disabling (Supercalc II needs it)
    jr .exit                                    ; Finish
.reset_block_cursor:
    ld a, (crt_status)                          ; Load CRT status
    and $fd                                     ; Reset bit 1 (block cursor)
    ld (crt_status), a                          ; Update CRT status
    jr .exit                                    ; Finish
.reset_cursor_off:
    ld a, (crt_status)                          ; Load CRT status
    and $fe                                     ; Reset bit 0 (cursor on)
    ld (crt_status), a                          ; Update CRT status
.exit:
    jp exit_esc_mode 

handle_esc_code:
                                                ; At this point A holds the value in esc_mode
    cp 2                                        ; ESC-Y waiting for row
    jp z, handle_escy_row
    cp 3
    jr z, handle_escy_col                       ; ESC-Y waiting for column

    cp 4
    jr z, handle_set_terminal_code              ; ESC-x waiting for code
    cp 5
    jr z, handle_reset_terminal_code            ; ESC-y waiting for code

                                                ; Handle ESC codes here
    ld a, c                                     ; Code to handle to a
    cp cntrl_x                                  ; Aborts current escape sequence
    jr z, exit_esc_mode
    cp 'H'                                      ; Cursor home
    jp z, cursor_home_crt
    cp 'C'                                      ; Cursor forward
    jp z, cursor_forward
    cp 'D'                                      ; Cursor backward
    jp z, cursor_backward
    cp 'B'                                      ; Cursor down
    jp z, cursor_down
    cp 'A'                                      ; Cursor up
    jp z, cursor_up
    cp 'I'                                      ; Reverse LF
    jp z, reverse_lf
    cp 'E'                                      ; Clear screen
    jp z, clear_screen_crt
    cp 'b'                                      ; Erase from beginning of screen to cursor (included)
    jp z, clear_screen_to_cursor
    cp 'J'                                      ; Erase from cursor (included) to end of the screen
    jp z, clear_screen_to_end
    cp 'l'                                      ; Clear current line
    jp z, clear_current_row
    cp 'o'                                      ; Clears current line to cursor (included)
    jp z, clear_row_to_cursor
    cp 'K'                                      ; Clear current line from cursor (included) to end
    jp z, clear_row_to_end
    cp 'L'                                      ; Inserts new blank line and shifts following lines down
    jp z, open_row_in_cursor
    cp 'M'
    jp z, close_row_in_cursor                   ; Deletes current line and scrolls up further lines (empty last line)
    cp 'N'
    jp z, delete_cursor_pos                     ; Deletes cursor pos and shifts rest of the line back one char
    cp 'n'
    jp z, cursor_pos_report                     ; Sends a cursor position report to stdout as
                                                ; ESC Y (row + 20) (col + 20), since our row and col are zero based
    cp 'j'                                      ; Saves cursor position
    jp z, save_cursor_pos
    cp 'k'                                      ; Restores cursor to saved position
    jp z, restore_cursor_pos
    cp 'Y'                                      ; Direct cursor addressing
    jp z, direct_cursor_mode
    cp 'x'                                      ; Set terminal configuration
    jp z, set_terminal_mode
    cp 'y'                                      ; Reset terminal configuration
    jp z, reset_terminal_mode
    cp 'p'                                      ; Enter reverse mode
    jr z, enter_inverse_mode
    cp 'q'                                      ; Exit reverse mode
    jr z, exit_inverse_mode
    cp 'F'
    jr z, enter_graphics_mode
    cp 'G'
    jr z, exit_graphics_mode
                                                ; If no match just cancel the current ESC sequence (unsupported)
exit_esc_mode:
    xor a 
    ld (esc_mode), a                            ; Clear value in esc_mode
    ret

cursor_pos_report:                              ; Not yet implemented. Needs buffer for console. So far just exit escape mode
    jr exit_esc_mode:

direct_cursor_mode:
    ld a, 2                                     ; Prepare to extract the row from next character
    ld (esc_mode), a                            ; Store into esc_mode
    ret

enter_inverse_mode:
    ld a, (crt_status)                          ; Load crt_status into A
    or $80                                      ; Set bit 7 (inverse mode)
    ld (crt_status), a                          ; Store crt_status back into memory
    jr exit_esc_mode                            ; Exit ESC mode

exit_inverse_mode:
    ld a, (crt_status)                          ; Load crt_status into A
    and $7f                                     ; Clear bit 7 (inverse mode)
    ld (crt_status), a                          ; Store crt_status back into memory
    jr exit_esc_mode                            ; Exit ESC mode

enter_graphics_mode:
    ld a, 66                                    ; Offset of the H19 graphics chars in our font
    ld (char_offs), a                           ; Store into char_offs
    jr exit_esc_mode                            ; Exit ESC mode

exit_graphics_mode:
    xor a                                       ; Clear A
    ld (char_offs), a                           ; Store into char_offs
    jr exit_esc_mode                            ; Exit ESC mode


show_cursor:
    ld a, (crt_status)                          ; Load crt_status into A
    and 1                                       ; Cursor modes are the lowest two bits of crt_status
    jr nz, .exit                                ; If not enabled, we are done
    and 2
    jr nz, .mask_block_cursor:
    ld a, %01001111                             ; Underline attribute on
    jr .apply
.mask_block_cursor:
    ld a, %10001111                             ; Reverse attribute on
.apply
    call apply_attributes_to_cursor
.exit:
    pop hl                                      ; Restore registers on exiting conout
    pop de                                      ; This is expected to be called as an exit hook to conout always
    pop bc
    ret

vram_in:
    ld a, 1
    out (rammode), a                            ; Bank VRAM in
hide_cursor:
    ld a, (crt_status)                          ; Load crt_status into A.
                                                ; Bit 0 : 0 cursor enabled, 1 cursor disabled
                                                ; Bit 1:  0 underscored cursor, 1 block cursor
    and 1                                       ; Is cursor enabled?
    ret nz                                      ; If not, we are done
    and 2
    jr nz, .mask_block_cursor
    ld a, %00001011                             ; High nibble: value to or, low nibble: mask to apply
    jr .apply
.mask_block_cursor:
    ld a, %00000111                             ; Just clear cursor attributes so far
.apply:
    call apply_attributes_to_cursor             ; We probably need to take into account the current attributes
    ret

set_terminal_mode:
    ld a, 4                                     ; Prepare to get the set terminal cfg value
    ld (esc_mode), a                            ; Set esc_mode for the state machine
    ret

reset_terminal_mode:
    ld a, 5                                     ; Prepare to get the reset terminal cfg value
    ld (esc_mode), a                            ; Set esc_mode for the state machine
    ret


vram_out:
    xor a
    out (rammode), a                            ; Bank TPA back in
    ld sp, (bdos_stack)                         ; Restore user stack
    jr show_cursor

cursor_forward:
    ld a, (col)                                 ; Load current column into a
    cp cols - 1                                 ; Are we on the last column?
    jr z, .nochange                             ; Already on the last column. Do nothing
    inc a                                       ; Increment column
    ld (col), a                                 ; Store it
.nochange:
    jr exit_esc_mode

cursor_backward:
    ld a, (col)                                 ; Load current column into a
    or a                                        ; Check if zero
    jr z, .nochange                             ; Already on the first column
    dec a                                       ; Decrement column
    ld (col), a                                 ; Store it
.nochange:
    jp exit_esc_mode

cursor_down:
    ld a, (row)                                 ; Load current row into a 
    cp rows - 2                                 ; Are we on the last row (line 24th)
    jr z, .nochange                             ; Do nothing if so
    inc a                                       ; Increment row 
    ld (row), a                                 ; Store 
.nochange:
    jp exit_esc_mode

cursor_up:
    ld a, (row)                                 ; Load current row into a 
    or a                                        ; Check if zero
    jr z, nochange_cu                           ; Do nothing if already on first row 
cursor_up_exec:
    dec a                                       ; Decrement row 
    ld (row), a                                 ; Store 
nochange_cu:
    jp exit_esc_mode

reverse_lf:
    ld a, (row)                                 ; Load current row into a 
    or a                                        ; Check if zero
    jr nz, cursor_up_exec                       ; If not, call cursor up
    call scroll_down                            ; Scroll down from cursor if already on first row
    jp exit_esc_mode

scroll_up:
    ld hl, scraddr + scanline                   ; Source address is second line of the screen
    ld de, scraddr                              ; Destination address is first line of the screen
    ld bc, scrsize - 2 * scanline               ; Size is screen size minus two lines (special line 25th)
    ldir                                        ; Transfer the data
    ld a, rows - 2
    jp clear_line

scroll_down:
    ld hl, scraddr + scrsize - scanline * 2 - 1     ; Last position of the 23th line of the screen
    ld de, scraddr + scrsize - scanline - 1         ; Last char of the 24th line of the screen (25th line is special)
    ld bc, scrsize - 2 * scanline                   ; Screen size minus two lines
    lddr                                            ; Reverse transfer to avoid overwriting
    xor a
    jp clear_line

clear_screen_crt:
    ld a, (row)
    cp rows - 1
    jr nc, .handle_25th_line
    call cls
    jr .exit
.handle_25th_line:
    call clear_line
.exit:
    jp exit_esc_mode

cursor_home_crt:
    call cursor_home
    jp exit_esc_mode

clear_screen_to_cursor:
    call _clear_row_to_cursor
    ld a, (row)                                 ; Check if we are in line zero
    or a
    jr z, .exit                                 ; In such case we are done
.clear_line_loop:
    dec a                                       ; Otherwise decrement line
    push af                                     ; Store current line and flags
    call clear_line                             ; Clear the line
    pop af                                      ; Restore line and flags
    jr nz, .clear_line_loop                     ; Repeat until we have cleared line zero
.exit:
    jp exit_esc_mode                            ; Exit escape mode 

clear_screen_to_end:
    call _clear_row_to_end                      ; Clear the current row to end
    ld a, (row)                                 ; Current row into A
    sub rows - 2                                ; Substract the total number of managed rows
    jr nc, .exit                                ; Done if we are on row 23 or higher
    neg                                         ; A holds now the number of additional rows to clear
    jr z, .exit                                 ; Exit directly if zero rows to clear
.clear_line_loop:
    dec a
    push af
    call clear_line
    pop af
    jr nz, .clear_line_loop
.exit:
    jp exit_esc_mode                            ; Exit escape mode

clear_current_row:
    ld a, (row)
    call clear_line
    jp exit_esc_mode                            ; Exit escape mode

clear_row_to_cursor:
    call _clear_row_to_cursor
    jp exit_esc_mode                            ; Exit escape mode

clear_row_to_end:
    call _clear_row_to_end
    jp exit_esc_mode                            ; Exit escape mode

_clear_row_to_cursor:
    call get_cursor_char_offset                 ; Cursor offset in HL
    ld de, scraddr                              ; Add screen base address
    add hl, de                                  ; Absolute address for cursor
    ld (hl), space                              ; Clear cursor position
    ld a, (col)                                 ; Check if we need to clear more positions in the current row
    or a                                        ; Are we in column zero?
    jr z, .clear_attributes                     ; If so, go to clear the row attributes
    ld b, a
    ld a, space
.clear_current_line:
    dec hl                                      ; Decrement char cursor
    ld (hl), a                                  ; Clear it
    djnz .clear_current_line                    ; Keep cleaning until we reach the beginning of the line
.clear_attributes:                              ; Clear now the attributes in the row
    call get_cursor_attrs_offset                ; Get attr offset for the cursor
    add hl, de                                  ; Add screen offset
    ld a, (col)                                 ; Check for odd or even character
    and 1                                       ; Is bit zero set?
    jr nz, .odd_cursor_pos                      ; If set this is an odd line (we need to clear both char attributes)
    ld a, $0F                                   ; If not, only the left nibble
    jr .apply_mask                              ; Mask prepared
.odd_cursor_pos:
    xor a                                       ; For the odd case we clear both nibbles
.apply_mask:
    and (hl)                                    ; Apply mask
    ld (hl), a                                  ; Apply to video memory
    ld a, (col)                                 ; Get the column again
    srl a                                       ; Each byte holds attributes for two characters
    or a                                        ; Check if column zero
    jr z, .exit                                 ; If in column zero wer are done
    ld b, a                                     ; Counter to B
    xor a                                       ; Clearing value to A
.clear_attrs_loop:
    inc hl                                      ; Attrs address increments as we move to the left in the row
    ld (hl), a 
    djnz .clear_attrs_loop
.exit:
    ret

_clear_row_to_end:
    call get_cursor_char_offset
    ld de, scraddr 
    add hl, de
    ld (hl), space
    ld a, (col)
    sub cols - 1
    neg
    jr z, .clear_attributes
    ld b, a
    ld a, space
.clear_char_loop:
    inc hl
    ld (hl), a
    djnz .clear_char_loop
.clear_attributes:    
    call get_cursor_attrs_offset
    add hl, de
    ld a, (col)                                 ; Check for odd or even character
    and 1                                       ; Is bit zero set?
    jr nz, .odd_cursor_pos                      ; If set this is an odd line (we need to clear the low order nibble)
    xor a                                       ; If not, both nibbles
    jr .apply_mask                              ; Mask prepared
.odd_cursor_pos:
    ld a, $F0                                   ; For the odd case we clear the low order nibble
.apply_mask:
    and (hl)                                    ; Apply mask
    ld (hl), a                                  ; Write into video memory
    ld a, (col)                                 ; Get the column again
    sub cols - 1
    neg                                         ; Calculate chars to the end of the line
    srl a                                       ; Each byte holds attributes for two characters -> Divide by 2
    or a                                        ; Check how many till the end of the line
    jr z, .exit                                 ; If in column zero wer are done
    ld b, a                                     ; Counter to B
    xor a                                       ; Clear A
.clear_attrs_loop:
    dec hl                                      ; Attributes decrement on increasing video ram position
    ld (hl), a                                  ; Clear both attributes on the byte
    djnz .clear_attrs_loop
.exit:
    ret

open_row_in_cursor:
    ld a, (row)                                 ; Current line to A
    sub rows - 1                                ; Substract total number of rows (excluding 25th line)
    neg                                         ; A holds the amount of rows to scroll down
    ld de, scanline                             ; Line size
    ld hl, 0                                    ; Initialize total size to move
.add_scanline:
    jr z, .rows_added                           ; Did we add all the row offsets? 
    add hl, de                                  ; Add line length to HL
    dec a                                       ; Decrement remaining rows
    jr .add_scanline
.rows_added:
    ld b, h
    ld c, l                                         ; HL to BC (length to copy)
    ld hl, scraddr + scrsize - scanline * 2 - 1     ; Last char of the n-1th line of the screen
    ld de, scraddr + scrsize - scanline - 1         ; Last char of the nth line of the screen
    lddr                                            ; Reverse transfer to avoid overwriting (scroll down)

    jp clear_current_row                        ; Finally clear the current row and exit

close_row_in_cursor:
    xor a
    ld l, a                                     ; Clear L
    ld a, (row)                                 ; Each row takes 128 bytes
    ld h, a                                     ; Load into H
    srl h                                       ; Shift the lower bit into L
    rr l                                        ; Load carry into L
    ld de, scraddr                              ; Base address of screen
    add hl, de                                  ; HL points to the row address
    ld d, h
    ld e, l                                     ; Pass it to DE
    ld bc, scanline                             ; Offset per line
    add hl, bc                                  ; HL points to the source address (1 line below)
    push hl                                     ; Preserve source for copy
    ld hl, scrsize                              ; HL = Screen size
    ld a, (row)                                 ; A = Current row
    inc a                                       ; One more line to remove
    or a                                        ; Clear carry
.substract_line:
    sbc hl, bc                                  ; Substract line length from size to copy
    dec a                                       ; One line less
    jr nz, .substract_line                      ; If lines remaining loop
    ld b, h
    ld c, l                                     ; Put length to copy into BC
    pop hl                                      ; Restore source address
    ldir                                        ; Perform the copy

    ld a, rows - 2                              ; Last line to clear (skip line 25th)
    call clear_line
    jp exit_esc_mode                            ; Exit escape mode

delete_cursor_pos:
    call get_cursor_char_offset                 ; Get cursor offset in HL
    ld de, scraddr                              ; Base address to DE
    add hl, de                                  ; Add base address
    ld (hl), space                              ; Clear cursor position
    ld a, $0F                                   ; Clear A (attributes)
    call apply_attributes_to_cursor             ; Load attributes into cursor position
    jp exit_esc_mode                            ; Exit escape mode

save_cursor_pos:
    ld a, (col)
    ld (saved_col), a                           ; col to saved_col
    ld a, (row)
    ld (saved_row), a                           ; row to saved_row
    jp exit_esc_mode                            ; Exit escape mode

restore_cursor_pos:
    ld a, (saved_col)
    ld (col), a                                 ; saved_col to col
    ld a, (saved_row)
    ld (row), a                                 ; saved_row to row
    jp exit_esc_mode                            ; Exit escape mode

get_cursor_char_offset:
    xor a
    ld l, a                                     ; Clear L
    ld a, (row)                                 ; Each row takes 128 bytes
    ld h, a                                     ; Load into H
    srl h                                       ; Shift the lower bit into L
    rr l                                        ; Load carry into L
    ld a, (col)                                 ; 1 byte per char
    add a, l                                    ; Add to row offset
    ld l, a                                     ; Load into L
    ret

get_cursor_attrs_offset:
    xor a
    ld l, a                                     ; Clear L
    ld a, (row)                                 ; Each row takes 128 bytes
    ld h, a                                     ; Load into H
    srl h                                       ; Shift the lower bit into L
    rr l                                        ; Load carry into L (carry is always zero after)
    ld a, (col)                                 ; Column gives the attribute address reversed and starting in 127
    rra                                         ; Four attribute bits per char
    cpl                                         ; Inverse 
    and $7F                                     ; Limit to 127 downwards
    add a, l                                    ; Add to row offset
    ld l, a                                     ; Load into L
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; A: b7-b4: Value to OR on the attributes
; A: b3-b0: Mask to apply in advance
apply_attributes_to_cursor:
    push af                                     ; A has the attributes to apply (high order nibble)
    call get_cursor_attrs_offset                ; Get attrs video offset
    ld de, scraddr                              ; Base screen address to DE
    add hl, de                                  ; Add screen base address
    ld a, (col)                                 ; Load column into A (checking if odd or even)
    and 1                                       ; Is it odd?
    pop de                                      ; Restore value to apply
    ld a, d                                     ; Copy value to A
    jr nz, .odd_column                          ; attributes in bits 3-0 (odd column)
                                                ; Even case 
    and $0F                                     ; Keep mask value
    sll a
    sll a
    sll a
    sll a                                       ; Move mask to the higher nibble, we put ones in the lower nibble too
    and (hl)                                    ; Combine with attribute value
    ld b, a                                     ; Save into B temporarily
    ld a, d                                     ; Restore attributes to apply
    and $F0                                     ; Mask it to avoid touching the other nibble
    jr .apply                                   ; Go to apply the value
.odd_column:                                    ; Attributes in bits 3-0 (odd column)
    and $0F                                     ; Keep the mask value
    or $F0                                      ; Protect the nibble belonging to the other attribute
    and (hl)                                    ; Apply mask to attribute value
    ld b, a                                     ; Store value in B
    ld a, d                                     ; Restore value from C, to be or'ed now
    srl a
    srl a
    srl a
    srl a                                       ; Shift the value to apply to the low nibble
.apply:
    or b                                        ; Combine with the other nibble
    ld (hl), a                                  ; Apply into cursor
    ret

cls:
    ld a, rows - 1                              ; Line 25th is special, not cleared as part of the main screen
.loopline:
    dec a
    push af
    call clear_line                             ; Clear line in A
    pop af
    jr nz, .loopline
cursor_home:
    xor a
    ld (col), a                                 ; Reset current column
    ld (row), a                                 ; Reset current row
    ret

;; Clears the line in A
clear_line:
    ld l, 0                                     ; Clear offset
    ld h, a                                     ; line to H
    srl h                                       ; Shift to the right (each line has 128 bytes)
    rr l                                        ; Get carry into L
    ld de, scraddr                              ; Base address
    add hl, de                                  ; HL holds now the row address
    ld (hl), space                              ; Clear first char in line (space)
    ld d, h
    ld e, l                                     ; DE <- HL
    inc de                                      ; Increment destination
    ld bc, 79                                   ; Chars to clear
    ldir                                        ; Propagate space
    inc de                                      ; Second attribute position
    inc hl                                      ; First attribute position
    ld (hl), 0                                  ; Clear first attribute
    ld bc, 47                                   ; Number of attributes to clear (We are clearing also the 8 bytes that are unused for simplicity)
    ldir                                        ; Propagate zero attribute
    ret


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; LIST (function 5)
; Write the character in C to the printer. 
; If the printer isn't ready, wait until it is.
;
list:
    ret                         ;Not implemented

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; LISTST (function 15)
; Return status of current printer device.
; Returns A=0 (not ready) or A=0FFh (ready).
;
listst:
    xor a                       ;Never ready
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; PUNCH / AUXOUT (function 6)
; Write the character in C to the "paper tape punch" - or 
; whatever the current auxiliary device is. If the device isn't ready, 
; wait until it is.
; This function is called PUNCH in CP/M 2.x, AUXOUT in CP/M 3.
;
punch:
    ret                         ;Not implemented

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; READER (function 7)
; Read a character from the "paper tape reader" - or 
; whatever the current auxiliary device is. If the device isn't ready, 
; wait until it is. The character will be returned in A. 
; If this device isn't implemented, return character 26 (^Z).
; This function is called READER in CP/M 2.x, AUXIN in CP/M 3.
;
reader:
    ld a, cntrl_z               ;Not implemented
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; HOME (function 8)
; Move the current drive to track 0.
;
home:
    ld c, 0                     ;Set track 0
    call settrk
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; SELDSK (function 9)
; Select the disc drive in register C (0=A:, 1=B: ...). Called with E=0 or 0FFFFh.
; If bit 0 of E is 0, then the disc is logged in as if new; 
; if the format has to be determined from the boot sector, for example, this will be done.
; If bit 0 if E is 1, then the disc has been logged in before. The disc is not accessed; 
; the DPH address (or zero) is returned immediately.
; SELDSK returns the address of a Disc Parameter Header in HL. 
; The exact format of a DPH varies between CP/M versions; note that under CP/M 3, 
; the DPH is in memory bank 0 and probably not visible to programs. 
; If the disc could not be selected it returns HL=0.
seldsk:
    ld hl, $0000                ; Error return code
    ld a, c
    cp disks                    ; Check disk below number of supported disks
    ret nc
    ld b, a
    inc b
    in a, (drvsel)              ; Bit 0: disk in A, bit 1: disk in B
.shift:
    rra
    djnz .shift
    ret nc                      ; No disk in the drive
    ld a, c
    ld (disk), a
    ld hl, dpbase
    rra                         ; Bit 0 to carry
    jr nc, .first
    ld hl, dpbase + 16
.first:
    bit 0, e
    ret nz                      ; Logged in before
    push hl
    ld hl, x_login              ; It can be a different disk now
    call diskcall
    pop hl
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; SETTRK (function 10)
; Set the track in BC - 0 based.
; Track = 2 * cylinder + side
settrk:
    ld a, c
    ld (track), a
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; SETSEC (function 11)
; Set the sector in BC. Under CP/M 1 and 2 a sector is 128 bytes. 
; Under CP/M 3 the sector size is given in the Disk Parameter Block.
setsec:
    ld a, c
    ld (sector), a
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; SECTRAN (function 16)
; Translate sector numbers to take account of skewing.
; On entry, BC=logical sector number (zero based) and DE=address of translation table. 
; On exit, HL contains physical sector number. On a system with hardware skewing, 
; this would normally ignore DE and return either BC or BC+1.
sectran:
    ld a, d                     ;Even though we have zeroed the translation vector in all DPHs
    or e                        ;BDOS can still call us with a zeroed translation table DE = 0.
    ex de, hl                   ;HL points to the translation table (if any)
    jr nz, do_translate         ;If DE was not zero, do the translatoin
    add hl, bc                  ;Otherwise just return the logical sector (no skewing)
    ret
do_translate:
    ld l, (hl)              ;Assuming less than 256 sectors we can discard the high byte
    ld h, 0
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; SETDMA (function 12)
; The next disc operation will read its data from (or write its data to) 
; the address given in BC.
setdma:
    ld l, c                 ;low order address
    ld h, b                 ;high order address
    ld (dmaad), hl          ;save the address
    ret


echo:
loop_char:
    ld a, (hl)
    or a
    ret z
    ld c, a
    call conout
    inc hl
    jr loop_char
    ret


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; READ (function 13)
; Read the currently set track and sector at the current DMA address. 
; Returns A=0 for OK, 1 for unrecoverable error, 0FFh if media changed.
; Must go in RAM since DMA Address could be in the low pages
read:
    ld hl, x_read
; Calls the disk code of the video bank in HL with its own stack. Returns its A.
diskcall:
    ld (disk_sp), sp
    ld a, 1
    out (rammode), a
    ld sp, diskstack
    call .jump
    ld l, a
    xor a
    out (rammode), a
    ld sp, (disk_sp)
    ld a, l
    or a
    ret
.jump:
    jp (hl)

; Copies B bytes between the sector buffer and the memory of the program, that can
; be in the same addresses as the video bank. Called with the video bank in.
buf_to_mem:                     ; HL buffer, DE memory
    ld c, (hl)
    xor a
    out (rammode), a
    ld a, c
    ld (de), a
    ld a, 1
    out (rammode), a
    inc hl
    inc de
    djnz buf_to_mem
    ret

mem_to_buf:                     ; HL buffer, DE memory
    xor a
    out (rammode), a
    ld a, (de)
    ld c, a
    ld a, 1
    out (rammode), a
    ld (hl), c
    inc hl
    inc de
    djnz mem_to_buf
    ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; WRITE (function 14)
; Write the currently set track and sector. C contains a deblocking code:
; C=0 - Write can be deferred
; C=1 - Write must be immediate
; C=2 - Write can be deferred, no pre-read is necessary.
; Returns A=0 for OK, 1 for unrecoverable error, 2 if disc is readonly, 0FFh if media changed.
; Must go in RAM because DMA address could be in the low pages
write:
    ld hl, x_write
    jr diskcall

bootmsg:
    byte "AquaBIOS 0.2", 0
kbd_map:
    db $7f,    2,  2,      1,  1,     'q', 'Q',   '1', '!',   'w', 'W',   '2', '"'
    db $fe,   '.', '>',   ';', '@',    cr , cr,   ':', '*',    bs, '\',   '=', '+'
    db $fd,   ',', '<',   'l', 'L',   'p', 'P',   '0', '?',   '/', '^',   '-', '_'
    db $fb,   'j', 'J',   'n', 'N',   'm', 'M',   'k', 'K',   'o', 'O',   '9', ')'
    db $f7,   'b', 'B',   'h', 'H',   'u', 'U',   '7', "'",   'i', 'I',   '8', '('
    db $ef,   'f', 'F',   'c', 'C',   'v', 'V',   'g', 'G',   'y', 'Y',   '6', '&'
    db $df,   'x', 'X',   'd', 'D',   'r', 'R',   '4', '$',   't', 'T',   '5', '%'
    db $bf,   'a', 'A',   ' ', ' ',   'z', 'Z',   's', 'S',   'e', 'E',   '3', '#'


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; BSS Area. Not included in BIOS image but
; initialized as part of cold boot sequence
bssstart:   equ $           ;Start of BSS area
disk:       defs    1
track:      defs    1
sector:     defs    1
dmaad:      defs    2
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Scratch RAM area for BDOS use
dirbf:    defs    128       ;scratch directory area
all00:    defs    25        ;allocation vector 0
chk00:    defs    32        ;check vector 0
all01:    defs    25        ;allocation vector 1
chk01:    defs    32        ;check vector 1
disk_sp:  defs    2         ;stack of the caller of the disk code
; Console state
charb:      defs    1
lastkey     defs    1
shift_flag  defs    1
ctrl_flag   defs    1
col:        defs    1
row:        defs    1
esc_mode:   defs    1
crt_status: defs    1       ;Crt status meaning
                            ;Bit 0: 0 cursor enabled, 1 cursor disabled
                            ;Bit 1: 0 underscore cursor, 1 block cursor
                            ;Bit 2: 1 enable 25th line, 0 disable 25th line
                            ;Bit 3: Unused
                            ;Bit 4, 7: Currently active attributes 
                            ;       Bit 4: Unused
                            ;       Bit 5: Unused
                            ;       Bit 6: Unused
                            ;       Bit 7: Reverse video
saved_col:      defs    1
saved_row:      defs    1
saved_char:     defs    1
char_offs:      defs    1
bdos_stack:     defs    2
bios_stack_top: defs    16
bios_stack:

bssend:     equ     $

    BLOCK 128 - (($ - BBASE) % 128)
    ASSERT $ == BBASE + biosfile
    export track
    export disk
    export sector
    export dmaad
    export buf_to_mem
    export mem_to_buf
