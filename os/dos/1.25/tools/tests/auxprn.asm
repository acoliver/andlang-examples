; Test fixture for INT 21h AH=03h (READER), 04h (PUNCH), 05h (LIST)
; and 2Eh (VERIFY). COM program, loads at PSP:100h with DS=ES=PSP.
;
; The fixture writes a known pattern to the AUX (COM1) and PRN (LPT1)
; devices through INT 21h, then exercises AH=03h and AH=2Eh, then
; terminates. The host harness checks the serial and parallel output
; files byte-for-byte against the pattern and the VGA markers.
;
; Sequence:
;   1. PUNCH "AUXPAT" (six AH=04h calls, DL = character).
;   2. LIST "PRNPAT" (six AH=05h calls, DL = character).
;   3. AH=2Eh AL=1 (verify on), then AH=2Eh AL=0 (verify off). No
;      disk write happens in this fixture, so these calls only prove
;      the dispatch accepts both values without disturbing the
;      pattern output.
;   4. READER (AH=03h): the BIOS int 14h ah=2 read blocks until a
;      byte arrives on COM1. The harness writes "Q" into the serial
;      input file after the pattern has been observed, so a correct
;      read returns 'Q' and the fixture prints 'Q' on the VGA screen
;      through AH=02h. A wrong read (immediate 0 or a stale byte)
;      prints '?' instead, and a hang never reaches the marker.
;   5. INT 21h AH=00h terminate; the shell must regain control.
;
; Observable result on the VGA text screen: 'Q' glued to the next
; prompt, then a fresh 'A>' prompt that DIR can be typed at. The
; serial output file must contain exactly 'AUXPAT', and the
; parallel output file exactly 'PRNPAT'.

        org     0x100

start:
        ; 1. PUNCH "AUXPAT" through AH=04h.
        mov     ah, 0x04
        mov     dl, 'A'
        int     0x21
        mov     ah, 0x04
        mov     dl, 'U'
        int     0x21
        mov     ah, 0x04
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x04
        mov     dl, 'P'
        int     0x21
        mov     ah, 0x04
        mov     dl, 'A'
        int     0x21
        mov     ah, 0x04
        mov     dl, 'T'
        int     0x21

        ; 2. LIST "PRNPAT" through AH=05h.
        mov     ah, 0x05
        mov     dl, 'P'
        int     0x21
        mov     ah, 0x05
        mov     dl, 'R'
        int     0x21
        mov     ah, 0x05
        mov     dl, 'N'
        int     0x21
        mov     ah, 0x05
        mov     dl, 'P'
        int     0x21
        mov     ah, 0x05
        mov     dl, 'A'
        int     0x21
        mov     ah, 0x05
        mov     dl, 'T'
        int     0x21

        ; 3. VERIFY on then off through AH=2Eh (AL masked to bit 0).
        mov     ax, 0x2E01
        int     0x21
        mov     ax, 0x2E00
        int     0x21

        ; 4. READER through AH=03h: blocks on the BIOS serial read
        ; until the harness injects 'Q' into the serial input file.
        mov     ah, 0x03
        int     0x21
        cmp     al, 'Q'
        jne     .badreader
        mov     ah, 0x02
        mov     dl, 'Q'
        int     0x21
        jmp     .terminate
.badreader:
        mov     ah, 0x02
        mov     dl, '?'
        int     0x21

.terminate:
        ; 5. Terminate; the shell must regain control.
        mov     ah, 0x00
        int     0x21

        ; Never reached: if the terminate dispatch fails, spin so the
        ; harness observes the missing prompt instead of a hang.
.hang:  jmp     .hang
