; Test fixture for DOS 1.25 reserved named character devices.
; COM program, loads at PSP:100h with DS=ES=PSP.
;
; Exercises the FCB device paths through INT 21h:
;   AH=16h CREATE, AH=0Fh OPEN, AH=14h SEQ READ, AH=15h SEQ WRITE,
;   AH=10h CLOSE, AH=23h FILESIZE, AH=11h SRCHFRST, AH=12h SRCHNXT,
;   AH=21h/22h RNDRD/RNDWRT, AH=27h/28h block read/write.
;
; Device coverage:
;   - NUL:  open, sequential write (returns 0, no disk entry),
;           sequential read (EOF status 1), FILESIZE RR=0,
;           search first hit with device-id result, search next
;           miss, close (0), CREATE (0).
;   - CON:  sequential write of "CONOUT" + CR/LF through the
;           FCB path (goes to VGA), then close.
;   - AUX:  sequential write of "AUXOUT" (COM1 serial port),
;           sequential read (harness injects bytes ending in
;           Ctrl-Z; expects partial status 3, first byte 'A').
;   - PRN:  sequential write of "PRNPAT" (LPT1 parallel port),
;           close.
;   - LPT1: alias open, sequential write "LPTPAT", close.
;   - COM1: alias open, sequential write "COMPAT", close.
;   - LST:  alias open, sequential write "LSTPAT", close.
;   - FILESIZE on CON zeroes RR and returns success.
;   - Block read/write on NUL: AH=28h CX=1 writes one record,
;     AH=27h CX=1 reads EOF (status 1, actual 0).
;
; The harness feeds COM1 input "A" then Ctrl-Z after receiving
; "AUXOUT", and the fixture expects the first AUX read byte to
; be 'A' with a partial status. A wrong EOF or full status
; prints the fail marker.
;
; Observable result: screen contains "DEV-PASS", serial-out.bin
; is exactly "AUXOUTCOMPAT", parallel-out.bin is exactly
; "PRNPATLPTPAT LSTPAT" (no spaces: PRNPAT+LPTPAT+LSTPAT).

        org     0x100

start:
        mov     dx, msg
        mov     ah, 09h
        int     21h

        ; ---- NUL: CREATE, write, read (EOF), FILESIZE, search, close.
        mov     dx, nulfcb
        mov     ah, 16h
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [nulfcb+24], 0FDh
        jne     fail
        cmp     word [nulfcb+14], 128
        jne     fail
        cmp     dword [nulfcb+16], 0
        jne     fail

        ; Write one record of NULs to NUL (must succeed, no disk).
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     dx, nulfcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [nulfcb+32], 1
        jne     fail
        ; Read NUL: EOF status 1. READDEV reaches ENDRDDEV with ZF
        ; clear, so DEVID bit 6 stays set.
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     dx, nulfcb
        mov     ah, 14h
        int     21h
        cmp     al, 1
        jne     fail
        cmp     byte [nulfcb+24], 0FDh
        jne     fail

        ; FILESIZE on NUL zeroes RR.
        mov     dword [nulfcb+33], 12345678h
        mov     dx, nulfcb
        mov     ah, 23h
        int     21h
        cmp     al, 0
        jne     fail
        cmp     word [nulfcb+33], 0
        jne     fail
        cmp     byte [nulfcb+35], 0
        jne     fail

        ; SRCHFRST NUL: hit, DTA[0]=0. SRCHDEV stores BX at FCB
        ; offset 16, so the device id in BH lands in byte 17.
        mov     dx, dta
        mov     ah, 1Ah
        int     21h
        mov     dx, nulfcb
        mov     ah, 11h
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [nulfcb+17], 0FDh
        jne     fail
        cmp     byte [dta], 0
        jne     fail
        cmp     byte [dta+1], 'N'
        jne     fail
        ; SRCHNXT after device hit: miss.
        mov     dx, nulfcb
        mov     ah, 12h
        int     21h
        cmp     al, 0FFh
        jne     fail

        ; Close NUL.
        mov     dx, nulfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- CON: write "CONOUT\r\n" through the FCB path.
        mov     dx, confcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [confcb+24], 0FFh
        jne     fail
        mov     dx, conpat
        mov     ah, 1Ah
        int     21h
        mov     dx, confcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, confcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; FILESIZE on CON zeroes RR.
        mov     dword [confcb+33], 0AAAAAAAAh
        mov     dx, confcb
        mov     ah, 23h
        int     21h
        cmp     al, 0
        jne     fail
        cmp     word [confcb+33], 0
        jne     fail
        cmp     byte [confcb+35], 0
        jne     fail

        ; ---- AUX: write "AUXOUT" then read back harness input.
        mov     dx, auxfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [auxfcb+24], 0FEh
        jne     fail
        mov     word [auxfcb+14], 6
        mov     dx, auxpat
        mov     ah, 1Ah
        int     21h
        mov     dx, auxfcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        mov     word [auxfcb+14], 128
        ; Harness injects 'A' then Ctrl-Z. Expect first byte 'A'
        ; and a partial status (3) because Ctrl-Z ended the record.
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     dx, auxfcb
        mov     ah, 14h
        int     21h
        cmp     al, 3
        jne     fail
        cmp     byte [buf], 'A'
        jne     fail
        mov     dx, auxfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- PRN: write "PRNPAT".
        mov     dx, prnfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [prnfcb+24], 0FBh
        jne     fail
        mov     dx, prnpat
        mov     ah, 1Ah
        int     21h
        mov     dx, prnfcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, prnfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- LPT1 alias: write "LPTPAT".
        mov     dx, lptfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [lptfcb+24], 0FBh
        jne     fail
        mov     dx, lptpat
        mov     ah, 1Ah
        int     21h
        mov     dx, lptfcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, lptfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- COM1 alias: write "COMPAT".
        mov     dx, comfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [comfcb+24], 0FEh
        jne     fail
        mov     dx, compat
        mov     ah, 1Ah
        int     21h
        mov     dx, comfcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, comfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- LST alias: write "LSTPAT".
        mov     dx, lstfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        cmp     byte [lstfcb+24], 0FCh
        jne     fail
        mov     dx, lstpat
        mov     ah, 1Ah
        int     21h
        mov     dx, lstfcb
        mov     ah, 15h
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, lstfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- Block I/O on NUL: AH=28h CX=1 writes one record,
        ; AH=27h CX=1 reads EOF (status 1, actual 0).
        mov     dx, nulfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     cx, 1
        mov     dx, nulfcb
        mov     ah, 28h
        int     21h
        cmp     al, 0
        jne     fail
        cmp     cx, 1
        jne     fail
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     cx, 1
        mov     dx, nulfcb
        mov     ah, 27h
        int     21h
        cmp     al, 1
        jne     fail
        cmp     cx, 0
        jne     fail
        mov     dx, nulfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        ; ---- Random write/read on NUL via AH=22h/21h.
        mov     dx, nulfcb
        mov     ah, 0Fh
        int     21h
        cmp     al, 0
        jne     fail
        mov     word [nulfcb+33], 0
        mov     word [nulfcb+35], 0
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     dx, nulfcb
        mov     ah, 22h
        int     21h
        cmp     al, 0
        jne     fail
        mov     dx, buf
        mov     ah, 1Ah
        int     21h
        mov     dx, nulfcb
        mov     ah, 21h
        int     21h
        cmp     al, 1
        jne     fail
        mov     dx, nulfcb
        mov     ah, 10h
        int     21h
        cmp     al, 0
        jne     fail

        mov     dx, pass
        mov     ah, 09h
        int     21h
        int     20h
fail:
        mov     dx, bad
        mov     ah, 09h
        int     21h
        int     20h

msg     db 'DEV-RUN$'
pass    db 'DEV-PASS$'
bad     db 'DEV-FAIL$'
conpat  db 'CONOUT', 13, 10, 1Ah
        times 119 db 0
auxpat  db 'AUXOUT', 1Ah
        times 121 db 0
prnpat  db 'PRNPAT', 1Ah
        times 121 db 0
lptpat  db 'LPTPAT', 1Ah
        times 121 db 0
compat  db 'COMPAT', 1Ah
        times 121 db 0
lstpat  db 'LSTPAT', 1Ah
        times 121 db 0
buf     times 128 db 0
dta     times 33 db 0A5h
nulfcb  db 0, 'NUL     ', '   '
        times 25 db 0
confcb  db 0, 'CON     ', '   '
        times 25 db 0
auxfcb  db 0, 'AUX     ', '   '
        times 25 db 0
prnfcb  db 0, 'PRN     ', '   '
        times 25 db 0
lptfcb  db 0, 'LPT1    ', '   '
        times 25 db 0
comfcb  db 0, 'COM1    ', '   '
        times 25 db 0
lstfcb  db 0, 'LST     ', '   '
        times 25 db 0
