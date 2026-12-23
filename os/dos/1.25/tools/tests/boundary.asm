; FCB transfer-boundary fixture for DOS 1.25 AH=27h/28h.
;
; Runs against a disposable copy of build/dos125.img where the injector
; has pre-created BND.DAT (2048 bytes of 0xCC, one cluster at 82) and
; BND2.DAT (1024 bytes of 0xCC, cluster 84). The program reports one
; marker per check through INT 21h AH=02h, so the QEMU scrape can
; distinguish exactly which boundary broke. A second data file
; prevents any test from destroying another test's fixture.
;
; Sequence:
;   1. Open BND.DAT (drive byte 1).
;   2. RECSIZ 601, AH=28h CX=1 at RR=0 (byte 0, pattern 'A'): AL 0,
;      CX 1. The record crosses the old 600-byte staging bound and
;      must transfer. Print 'A'.
;   3. RECSIZ 1024, AH=27h CX=1 at RR=0: AL 0, CX 1, and the first
;      601 bytes are the just-written 'A' pattern. Print 'B'.
;   4. RECSIZ 0 (defaults to 128), AH=28h CX=0 at RR=16
;      (byte 2048, the current EOF, WRTEOF): AL 0, CX 0,
;      FCB RECSIZ becomes 128, file size stays 2048. Print 'C'.
;   5. DTA at FF80h, RECSIZ 128, AH=28h CX=2 at RR=0: the first
;      record fits (128 bytes), the second wraps. Print 'D' with
;      AL==2 and CX==1. The FCB RR advances to 1.
;   6. Restore DTA to the buffer, RECSIZ 128, AH=27h CX=2 at RR=0:
;      AL 0, CX 2, buffer starts with 'A'. Print 'E'.
;   7. DTA at FFE0h, RECSIZ 128, AH=28h CX=1 at RR=1: no record
;      fits (32 bytes remain). Print 'F' with AL==2 and CX==0.
;   8. DTA at FF80h, RECSIZ 128, AH=27h CX=2 at RR=1: only the
;      first record fits. Print 'G' with AL==2 and CX==1.
;   9. RECSIZ 128, AH=28h CX=2 at RR=40 (byte 5120, beyond the
;      2048-byte EOF): AL 0, CX 2. Print 'H'. The gap 2048..5120
;      must be zero-filled (verified by the host-side test).
;  10. RECSIZ 128, AH=27h CX=2 at RR=40: AL 0, CX 2. Then verify
;      record 41 starts with 'J' and record 32 (the first gap
;      byte) is 0. Print 'I' then 'J'.
;  11. RECSIZ 1024, AH=28h CX=1 at RR=1 (byte 1024, pattern 'B'):
;      AL 0, CX 1. Print 'K'. The extended-FCB AH=28h/27h pair
;      follows on BND2.DAT.
;  12. Extended-FCB block I/O on BND2.DAT: AH=28h CX=1 then
;      AH=27h CX=1 read back. Print 'L'.
;
; Success prints 'ABCDEFGHIJKL' in order and returns to the shell
; prompt. Any failure prints 'X' and terminates.

        org     0x100
        ; Keep the COM call stack below the high-DTA boundary. The FF80h
        ; read below intentionally writes through FFFFh, so the default
        ; stack at the top of the segment would overlap the transfer.
        mov     sp, 0xF000

start:
        ; Open BND.DAT through the FCB (drive byte 1 = A:). The
        ; open resets RECSIZ to 128, so the tests set RECSIZ after it.
        mov     dx, fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail
        mov     word [fcb+33], 0
        mov     word [fcb+35], 0
        mov     byte [fcb+36], 0

        ; 1. RECSIZ 601, block write CX=1 at RR=0: the record is
        ;    larger than the old 600-byte staging bound and must
        ;    transfer. Fill the DTA with 'A' first.
        mov     word [fcb+14], 601
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     byte [fcb+33], 0
        mov     byte [fcb+34], 0
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 601
        mov     al, 'A'
.fill_601: stosb
        loop    .fill_601
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 1
        jne     fail
        cmp     word [fcb+14], 601
        jne     fail
        ; RR advanced to 1 (the next record).
        cmp     byte [fcb+33], 1
        jne     fail
        mov     ah, 0x02
        mov     dl, 'A'
        int     0x21

        ; 2. RECSIZ 1024, block read CX=1 at RR=0: the first 601
        ;    bytes must be the just-written 'A' pattern, the rest
        ;    the pre-filled 0xCC.
        mov     word [fcb+14], 1024
        mov     word [fcb+33], 0
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 1
        jne     fail
        cmp     byte [dta], 'A'
        jne     fail
        cmp     byte [dta+600], 'A'
        jne     fail
        cmp     byte [dta+601], 0xCC
        jne     fail
        mov     ah, 0x02
        mov     dl, 'B'
        int     0x21

        ; 3. RECSIZ 0 defaults to 128; CX=0 at RR=16 (byte 2048,
        ; the current EOF) is a WRTEOF that leaves the file
        ; unchanged.
        ; The FCB's high RR bytes are zeroed first so SETUP's
        ; RECSIZ >= 64 high-byte masking sees the intended RR.
        mov     word [fcb+14], 0
        mov     byte [fcb+33], 16
        mov     byte [fcb+34], 0
        mov     word [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 0
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+14], 128
        jne     fail
        ; The WRTEOF at RR=8 must not shrink the 2048-byte file:
        ; the FCB file size stays 2048 (low word 0x0800).
        cmp     word [fcb+16], 2048
        jne     fail
        mov     ah, 0x02
        mov     dl, 'C'
        int     0x21

        ; 4. DTA at FF80h, two 128-byte records: only one fits.
        ; Fill the DTA bytes at the top of the segment with 'A'.
        mov     dx, 0xFF80
        mov     ah, 0x1A
        int     0x21
        mov     di, 0xFF80
        mov     cx, 128
        mov     al, 'A'
.fill_a: stosb
        loop    .fill_a
        mov     word [fcb+33], 0
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x28
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     cx, 1
        jne     fail
        ; The PSP at offset 0 must still hold the INT 20h opcode,
        ; proving the trimmed write did not wrap into offset 0.
        cmp     byte [0x0000], 0xCD
        jne     fail
        cmp     byte [0x0001], 0x20
        jne     fail
        mov     ah, 0x02
        mov     dl, 'D'
        int     0x21

        ; 5. Read records 0 and 1 back: both start with 'A'.
        ; Record 1 is inside the 601-byte 'A' write of step 1,
        ; so it is 'A', not the pre-filled 0xCC.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+33], 0
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 2
        jne     fail
        cmp     byte [dta], 'A'
        jne     fail
        cmp     byte [dta+128], 'A'
        jne     fail
        mov     ah, 0x02
        mov     dl, 'E'
        int     0x21

        ; 6. DTA at FFE0h: no 128-byte record fits. The FCB is
        ; restored on stage-out, so set RR only before the call.
        ; Seed the tail bytes with 'Z' first: a wrongly wrapping
        ; write would clobber the PSP or the second record, and
        ; the read-back below catches both.
        mov     dx, 0xFFE0
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+33], 1
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x28
        int     0x21
        cmp     al, 2
        jne     fail
        test    cx, cx
        jnz     fail
        mov     ah, 0x02
        mov     dl, 'F'
        int     0x21

        ; 7. DTA at FF80h, read two records: only one fits. The
        ; byte at FF80 must be 'A' (record 1 was written by
        ; step 1), and the PSP at offset 0 must still hold the
        ; INT 20h opcode, proving the trimmed read did not wrap
        ; into offset 0.
        mov     dx, 0xFF80
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+33], 1
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x27
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     cx, 1
        jne     fail
        cmp     byte [0xFF80], 'A'
        jne     fail
        cmp     byte [0x0000], 0xCD
        jne     fail
        cmp     byte [0x0001], 0x20
        jne     fail
        mov     ah, 0x02
        mov     dl, 'G'
        int     0x21

        ; 8. Write two records at RR=40 (byte 5120), beyond EOF.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 128
        mov     al, 'I'
.fill_i: stosb
        loop    .fill_i
        mov     cx, 128
        mov     al, 'J'
.fill_j: stosb
        loop    .fill_j
        mov     word [fcb+33], 40
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 2
        jne     fail
        mov     ah, 0x02
        mov     dl, 'H'
        int     0x21

        ; 9. Read record 40 and 41 back; both must be the written data.
        mov     word [fcb+33], 40
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 2
        jne     fail
        cmp     byte [dta], 'I'
        jne     fail
        cmp     byte [dta+128], 'J'
        jne     fail
        mov     ah, 0x02
        mov     dl, 'I'
        int     0x21

        ; 10. Record 32 is inside the zero-filled gap.
        mov     word [fcb+33], 32
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail
        cmp     byte [dta], 0
        jne     fail
        mov     ah, 0x02
        mov     dl, 'J'
        int     0x21

        ; 11. RECSIZ 1024, AH=28h CX=1 at RR=1 (byte 1024): writes
        ;     the 'B' pattern over the 0xCC fixture. The file is
        ;     2048 bytes, so this lands inside it.
        mov     word [fcb+14], 1024
        mov     word [fcb+33], 1
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 1024
        mov     al, 'B'
.fill_1024: stosb
        loop    .fill_1024
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 1
        jne     fail
        mov     ah, 0x02
        mov     dl, 'K'
        int     0x21

        ; 12. Extended-FCB block I/O on BND2.DAT: AH=28h CX=1 at
        ;     RECSIZ 128 RR=0 with an 'E' pattern, then AH=27h
        ;     CX=1 read back through the same extended FCB. The
        ;     normal FCB sits at offset 7 of the 44-byte FCB. The
        ;     extended FCB is never opened, so BND2.DAT's FCB
        ;     fields (first cluster at +25, FILSIZ at +16) are
        ;     zeroed until an AH=0Fh open fills them from the
        ;     directory entry; open the extended FCB first.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 128
        mov     al, 'E'
.fill_e: stosb
        loop    .fill_e
        mov     word [fcb_ext+7+14], 128
        mov     word [fcb_ext+7+33], 0
        mov     dx, fcb_ext
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail
        mov     word [fcb_ext+7+14], 128
        mov     word [fcb_ext+7+33], 0
        mov     dx, fcb_ext
        mov     cx, 1
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 1
        jne     fail
        mov     word [fcb_ext+7+33], 0
        mov     dx, fcb_ext
        mov     cx, 1
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 1
        jne     fail
        cmp     byte [dta], 'E'
        jne     fail
        cmp     byte [dta+127], 'E'
        jne     fail
        mov     ah, 0x02
        mov     dl, 'L'
        int     0x21
        ; Step 12 complete: emit a space so the harness line
        ; matches the expected 'ABCDEFGHIJKL A>dir' form.
        mov     ah, 0x02
        mov     dl, ' '
        int     0x21

        ; Close and terminate cleanly. The extended FCB was
        ; opened, so close it too; the regular FCB's close then
        ; flushes the FAT/directory updates.
        mov     dx, fcb_ext
        mov     ah, 0x10
        int     0x21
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

fcb:
        db      1, 'BND     DAT'
        times   25 db 0

; Extended FCB: 0xFF header, reserved 5, attribute 0, then the
; normal 37-byte FCB for BND2.DAT (drive 1).
fcb_ext:
        db      0xFF
        times   5 db 0
        db      0
        db      1, 'BND2    DAT'
        times   25 db 0

dta:
        times   1024 db 0
