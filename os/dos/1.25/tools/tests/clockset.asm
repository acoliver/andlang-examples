; Test fixture: INT 21h AH=2Bh (SETDATE) and AH=2Dh (SETTIME), and the
; getters AH=2Ah/2Ch that must observe the set values through the RTC.
; COM program, loads at PSP:100h with DS=ES=PSP.
;
; The harness boots with -rtc base=2024-02-29T17:48:20,clock=vm, so the
; clock starts on a leap day. Each step prints one marker through
; INT 21h AH=02h ('X' on failure, the step letter on success) and the
; test asserts on the VGA text screen. The marker for step 8 is only
; printed when the second GETTIME read is strictly later than the
; first, which proves the VM clock kept running between the reads.
;
;   1. SETDATE 2024-02-29 (valid leap day) -> AL=0, then GETDATE
;      returns CX=2024, DX=02/29, AL=4 (Thursday).
;   2. SETDATE 2023-02-29 (not a leap year) -> AL=FF.
;   3. SETDATE 2024-13-01 (month 13) -> AL=FF.
;   4. SETDATE 1979-01-01 (before 1980) -> AL=FF.
;   5. After the three failures, GETDATE still returns 2024-02-29,
;      proving the failures left the RTC untouched.
;   6. SETTIME 10:20:30.47 -> AL=0, then GETTIME returns CX=10:20,
;      DH=30, and DL in 40..55: the fractional set is honoured, not
;      truncated to whole seconds.
;   7. SETTIME 24:00:00.00 -> AL=FF, SETTIME 10:20:60.00 -> AL=FF,
;      and SETTIME 10:20:30.100 -> AL=FF (hundredths > 99).
;   8. After the failures, GETTIME still returns 10:20:30 with a
;      nonzero DL (the failures did not re-anchor the clock), and a
;      second GETTIME about 1.2 seconds later returns seconds
;      39..41 with a strictly larger DX, proving the clock advances
;      and hundredths roll over across second boundaries.
;   9. Calendar rollover, leap day: SETDATE 2024-02-28 (Wednesday,
;      AL=3), then SETTIME 23:59:59.95 and GETTIME returns
;      23:59:59 with DL 95..99. After 22 BIOS ticks GETTIME
;      returns 00:00:00..03 (not 23:59 again) and GETDATE returns
;      2024-02-29 (Thursday, AL=4): the date advanced with the
;      time, through the RTC, not just the tick anchor.
;  10. Calendar rollover, month end: SETDATE 2024-02-29
;      (Thursday, AL=4), then SETTIME 23:59:59.95 and GETTIME
;      returns 23:59:59 with DL 95..99. After 22 BIOS ticks
;      GETTIME returns 00:00:00..03 and GETDATE returns
;      2024-03-01 (Friday, AL=5).
;  11. Calendar rollover, year end: SETDATE 2024-12-31
;      (Tuesday, AL=2), then SETTIME 23:59:59.95 and GETTIME
;      returns 23:59:59 with DL 95..99. After 22 BIOS ticks
;      GETTIME returns 00:00:00..03 and GETDATE returns
;      2025-01-01 (Wednesday, AL=3).

        org     0x100

start:
        ; Exercise RAWIO with both initial ZF states and preserve CF.
        mov     dx, 0xff
        mov     ax, 0x0c06
        or      ax, ax
        stc
        int     0x21
        jnz     fail
        jnc     fail
        test    al, al
        jnz     fail
        ; BIOS keyboard injection lets us test status without a timing race.
        mov     ah, 5
        mov     cx, 0x1e61
        int     0x16
        mov     ah, 0x0b
        int     0x21
        cmp     al, 0xff
        jne     fail
        mov     dx, 0xff
        mov     ah, 6
        clc
        int     0x21
        jz      fail
        jc      fail
        cmp     al, 'a'
        jne     fail
        mov     ah, 0x0b
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 5
        mov     cx, 0x3062
        int     0x16
        mov     ax, 0x0c06
        mov     dx, 0xff
        int     0x21
        jnz     fail
        mov     ah, 6
        mov     dl, 'K'
        int     0x21
        ; 1. SETDATE 2024-02-29 (leap day), then GETDATE.
        mov     cx, 2024
        mov     dx, 0x021d
        mov     ah, 0x2b
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x021d
        jne     fail
        cmp     al, 4                 ; Thursday
        jne     fail
        call    mark1

        ; 2. SETDATE 2023-02-29: not a leap year.
        mov     cx, 2023
        mov     dx, 0x021d
        mov     ah, 0x2b
        int     0x21
        cmp     al, 0xff
        jne     fail
        call    mark2

        ; 3. SETDATE 2024-13-01: month 13.
        mov     cx, 2024
        mov     dx, 0x0d01
        mov     ah, 0x2b
        int     0x21
        cmp     al, 0xff
        jne     fail
        call    mark3

        ; 4. SETDATE 1979-01-01: before 1980.
        mov     cx, 1979
        mov     dx, 0x0101
        mov     ah, 0x2b
        int     0x21
        cmp     al, 0xff
        jne     fail
        call    mark4

        ; 5. GETDATE still 2024-02-29 after the failures.
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x021d
        jne     fail
        cmp     al, 4
        jne     fail
        call    mark5

        ; 6. SETTIME 10:20:30.47, then GETTIME. The kernel should
        ;    return CX=10:20, DH=30, and a DL in the requested
        ;    neighbourhood: the fractional set is honoured.
        mov     cx, 0x0a14
        mov     dx, 0x1e2f
        mov     ah, 0x2d
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x2c
        int     0x21
        cmp     cx, 0x0a14
        jne     fail
        cmp     dh, 30
        jne     fail
        cmp     dl, 40
        jb      fail
        cmp     dl, 55
        ja      fail
        call    mark6

        ; 7. SETTIME 24:00:00.00, 10:20:60.00 and 10:20:30.100: all
        ;    rejected. The last case is hundredths > 99, which the
        ;    original MSDOS.ASM SETTIME also rejects.
        mov     cx, 0x1800
        mov     dx, 0x0000
        mov     ah, 0x2d
        int     0x21
        cmp     al, 0xff
        jne     fail
        mov     cx, 0x0a14
        mov     dx, 0x3c00
        mov     ah, 0x2d
        int     0x21
        cmp     al, 0xff
        jne     fail
        mov     cx, 0x0a14
        mov     dx, 0x1e64            ; hundredths 100
        mov     ah, 0x2d
        int     0x21
        cmp     al, 0xff
        jne     fail
        call    mark7

        ; 8. GETTIME still 10:20:30 with a nonzero DL after the
        ;    failures, and the clock advances across second
        ;    boundaries: a second read, about 1.2 seconds later,
        ;    returns second 31 (rollover from 30) with a
        ;    strictly larger DX.
        mov     ah, 0x2c
        int     0x21
        cmp     cx, 0x0a14
        jne     fail
        cmp     dh, 30
        jne     fail
        test    dl, dl
        jz      fail
        ; Wait 22 actual timer interrupts, independent of BIOS AH=86h.
        xor     ah, ah
        int     0x1a
        mov     si, dx
.tick:  hlt
        xor     ah, ah
        int     0x1a
        sub     dx, si
        cmp     dx, 22
        jb      .tick
        mov     ah, 0x2c
        int     0x21
        cmp     cx, 0x0a14
        jne     fail
        cmp     dh, 31
        jne     fail
        cmp     dl, 62
        jb      fail
        cmp     dl, 85
        ja      fail
        call    mark8

        ; 9. Leap-day rollover: SETDATE 2024-02-28 (Wednesday),
        ;    then SETTIME 23:59:59.95. GETTIME returns 23:59:59
        ;    with DL 95..99, then 22 BIOS ticks later GETTIME
        ;    returns 00:00:00..03 and GETDATE returns 2024-02-29
        ;    (Thursday, AL=4). The date must advance with the
        ;    time, read back through the RTC.
        mov     cx, 2024
        mov     dx, 0x021c
        mov     ah, 0x2b
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x021c
        jne     fail
        cmp     al, 3                 ; Wednesday
        jne     fail
        call    set_midnight
        call    check_midnight
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x021d
        jne     fail
        cmp     al, 4                 ; Thursday
        jne     fail
        call    mark9

        ; 10. Month-end rollover: SETDATE 2024-02-29 (Thursday),
        ;     then the same 23:59:59.95 wait. GETDATE must return
        ;     2024-03-01 (Friday, AL=5).
        mov     cx, 2024
        mov     dx, 0x021d
        mov     ah, 0x2b
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x021d
        jne     fail
        cmp     al, 4                 ; Thursday
        jne     fail
        call    set_midnight
        call    check_midnight
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x0301
        jne     fail
        cmp     al, 5                 ; Friday
        jne     fail
        call    markA

        ; 11. Year-end rollover: SETDATE 2024-12-31 (Tuesday),
        ;     then the same 23:59:59.95 wait. GETDATE must return
        ;     2025-01-01 (Wednesday, AL=3).
        mov     cx, 2024
        mov     dx, 0x0c1f
        mov     ah, 0x2b
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2024
        jne     fail
        cmp     dx, 0x0c1f
        jne     fail
        cmp     al, 2                 ; Tuesday
        jne     fail
        call    set_midnight
        call    check_midnight
        mov     ah, 0x2a
        int     0x21
        cmp     cx, 2025
        jne     fail
        cmp     dx, 0x0101
        jne     fail
        cmp     al, 3                 ; Wednesday
        jne     fail
        call    markB

        ; All steps passed: print 'P' and terminate via AH=00h.
        mov     ah, 0x02
        mov     dl, 'P'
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

mark1:
        mov     ah, 0x02
        mov     dl, '1'
        int     0x21
        ret
mark2:
        mov     ah, 0x02
        mov     dl, '2'
        int     0x21
        ret
mark3:
        mov     ah, 0x02
        mov     dl, '3'
        int     0x21
        ret
mark4:
        mov     ah, 0x02
        mov     dl, '4'
        int     0x21
        ret
mark5:
        mov     ah, 0x02
        mov     dl, '5'
        int     0x21
        ret
mark6:
        mov     ah, 0x02
        mov     dl, '6'
        int     0x21
        ret
mark7:
        mov     ah, 0x02
        mov     dl, '7'
        int     0x21
        ret
mark8:
        mov     ah, 0x02
        mov     dl, '8'
        int     0x21
        ret
mark9:
        mov     ah, 0x02
        mov     dl, '9'
        int     0x21
        ret
markA:
        mov     ah, 0x02
        mov     dl, 'A'
        int     0x21
        ret
markB:
        mov     ah, 0x02
        mov     dl, 'B'
        int     0x21
        ret

; SETTIME 23:59:59.95, then GETTIME must return CX=23:59, DH=59
; and DL 95..99 (the fractional set is honoured at the day edge).
set_midnight:
        mov     cx, 0x173b
        mov     dx, 0x3b5f            ; seconds 59, hundredths 95
        mov     ah, 0x2d
        int     0x21
        test    al, al
        jnz     fail
        mov     ah, 0x2c
        int     0x21
        cmp     cx, 0x173b
        jne     fail
        cmp     dh, 59
        jne     fail
        cmp     dl, 95
        jb      fail
        cmp     dl, 99
        ja      fail
        ret

; Wait 22 BIOS ticks (about 1.21 s, enough for the 23:59:59.95
; anchor to cross midnight), then GETTIME must return CX=00:00
; and DH 0..3 (not 23:59 again). The matching GETDATE is checked
; by the caller, after this routine returns.
check_midnight:
        xor     ah, ah
        int     0x1a
        mov     si, dx
.wait:  hlt
        xor     ah, ah
        int     0x1a
        sub     dx, si
        cmp     dx, 22
        jb      .wait
        mov     ah, 0x2c
        int     0x21
        cmp     cx, 0x0000
        jne     fail
        cmp     dh, 3
        ja      fail
        ret
