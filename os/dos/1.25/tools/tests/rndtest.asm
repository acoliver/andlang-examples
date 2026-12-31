; Random FCB regression fixture (DOS 1.25 AH=21h/22h/28h).
;
; Runs against a disposable copy of build/dos125.img where the
; injector has pre-created RND.DAT with 512 bytes of 0xCC and the
; shell is launched by the test script. It prints one marker per
; check, so the QEMU scrape can distinguish exactly which service
; broke:
;
;   1. AH=0Fh open RND.DAT (drive byte 1) -> 'O' (or 'X' on failure)
;   2. AH=22h write one 16-byte record at RR=32 -> 'W'
;   3. AH=21h read record 32 back and compare bytes 0..15 -> 'R'
;   4. AH=28h write CX=4 records of 16 bytes at RR=64 (64 bytes
;      total) -> 'B' when status 0 and CX returns 4; then check
;      the FCB: RR must be 68 and NR must be 68.
;   5. AH=21h read record 67 back (the last block record) -> 'E'
;   6. Drive byte 9 (invalid) via AH=22h -> 'D' when AL == 0xFF,
;      then reopen so the FCB is clean again.
;
; Success prints "OWRBE D" in order (markers O W R B E, then D),
; then terminates through INT 21h AH=00h. The FCB is opened with
; drive byte 1 (A:) so the drive-decode path is exercised, not
; only the current-drive default. The record layout uses a 16-byte
; record size and a small DTA, and the block write uses a CX
; larger than 1 with a multi-record range, as in BLKWRT.

        org     0x100

start:
        ; Set the DTA to the record buffer.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21

        ; FILESIZE: default 128, then a partial final 30-byte record.
        mov     dx, fcb
        mov     byte [fcb+36], 0xa5
        mov     ah, 0x23
        int     0x21
        test    al, al
        jnz     fail
        cmp     word [fcb+33], 8
        jne     fail
        cmp     byte [fcb+36], 0xa5
        jne     fail
        mov     word [fcb+14], 30
        mov     ah, 0x23
        int     0x21
        test    al, al
        jnz     fail
        cmp     word [fcb+33], 35
        jne     fail
        cmp     word [fcb+35], 0
        jne     fail
        cmp     word [fcb+14], 30
        jne     fail
        ; SETRNDREC: extent 2 and NR 7 map to record 263.
        mov     word [fcb+12], 2
        mov     byte [fcb+32], 7
        mov     ah, 0x24
        int     0x21
        cmp     word [fcb+33], 263
        jne     fail
        mov     word [fcb+12], 0
        mov     byte [fcb+32], 0
        ; 1. Open RND.DAT through the FCB (drive byte 1 = A:).
        mov     dx, fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x02
        mov     dl, 'O'
        int     0x21

        ; Prepare a 16-byte record: 0x41..0x50.
        mov     di, dta
        mov     cx, 16
        mov     al, 0x41
.fill:  stosb
        inc     al
        loop    .fill
        ; Record size 16, RR = 32.
        mov     word [fcb+14], 16
        mov     word [fcb+33], 32
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0

        ; 2. Random write (AH=22h) at RR=32.
        mov     dx, fcb
        mov     ah, 0x22
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x02
        mov     dl, 'W'
        int     0x21

        ; Scrub the DTA and read the record back (AH=21h).
        mov     di, dta
        mov     cx, 16
        mov     al, 0xCC
.scrub: stosb
        loop    .scrub
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail_read
        mov     si, dta
        mov     cx, 16
        mov     al, 0x41
.check: cmp     [si], al
        jne     fail_cmp
        inc     al
        inc     si
        loop    .check
        mov     ah, 0x02
        mov     dl, 'R'
        int     0x21
        ; Flush the dirty sector buffer so the first random write is
        ; on disk before the block write at EOF. The close below does
        ; this too, but the block write must not rely on a stale
        ; buffer holding the record-32 sector.
        mov     ah, 0x0D
        int     0x21

        ; 3. Block write (AH=28h): CX=4 records of 16 bytes at RR=64.
        mov     di, dta
        mov     cx, 64
        mov     al, 0x61
.fill2: stosb
        inc     al
        loop    .fill2
        mov     word [fcb+33], 64
        mov     dx, fcb
        mov     cx, 4
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 4
        jne     fail
        ; RR must advance past the block (FINBLK): 64 + 4 = 68,
        ; and NR (offset 32) must be 68 mod 128.
        cmp     word [fcb+33], 68
        jne     fail
        cmp     byte [fcb+32], 68
        jne     fail
        mov     ah, 0x02
        mov     dl, 'B'
        int     0x21

        ; 4. Read record 67 back (the last record of the block).
        mov     di, dta
        mov     cx, 16
        mov     al, 0xCC
.scrub2: stosb
        loop    .scrub2
        mov     word [fcb+33], 67
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail
        ; Block byte 48 is the first byte of record 67: 0x61+48.
        cmp     byte [dta], 0x91
        jne     fail
        cmp     byte [dta+15], 0xA0
        jne     fail
        mov     ah, 0x02
        mov     dl, 'E'
        int     0x21

        ; 5. Invalid drive byte 9 via AH=22h: must return 0xFF.
        mov     byte [fcb], 9
        mov     dx, fcb
        mov     ah, 0x22
        int     0x21
        cmp     al, 0xFF
        jne     fail
        mov     ah, 0x02
        mov     dl, 'D'
        int     0x21

        ; Close and terminate cleanly.
        mov     byte [fcb], 1
        mov     dx, fcb
        mov     ah, 0x10
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang:  jmp     .hang

fail:
        mov     ah, 0x02
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang2: jmp     .hang2

fail_read:
        mov     ah, 0x02
        mov     dl, '!'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang3: jmp     .hang3

fail_cmp:
        mov     ah, 0x02
        mov     dl, '?'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang4: jmp     .hang4

fcb:
        db      1, 'RND     DAT'
        times   25 db 0

dta:
        times   128 db 0
