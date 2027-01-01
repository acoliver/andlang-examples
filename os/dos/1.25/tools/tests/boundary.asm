
; FCB transfer-boundary fixture for DOS 1.25 AH=0Fh/10h and AH=27h/28h.
;
; Runs against a disposable copy of build/dos125.img where the injector
; has pre-created BND.DAT (2048 bytes of 0xCC, clusters 85 and 87) and
; BND2.DAT (1024 bytes of 0xCC, cluster 86). The program reports one
; marker per check through INT 21h AH=02h, so the QEMU scrape can
; distinguish exactly which boundary broke. A second data file
; prevents any test from destroying another test's fixture.
;
; Expected values follow the released MSDOS.ASM SETUP/PARTSEG:
;   * A transfer whose DTA offset plus length reaches 64 KiB reports 2,
;     even when every record still moves (steps 14, 15 and 12b).
;   * A request trimmed to zero records reports 2 and stores record zero
;     in NR/extent (sequential) or RR/NR/extent (random and block).
;   * Added steps: 12b (exact segment end), 18b (EOF inside the first
;     piece), 31 (512 records at
;     offset zero), 31b/31c (piece and cluster boundaries), 31d (extended
;     FCB), 32 (persisted gap evidence).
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
;      is allocated but not written.
;  10. RECSIZ 128, AH=27h CX=2 at RR=40: AL 0, CX 2. Then verify
;      record 41 starts with 'J' and record 32 (the first gap
;      byte) is 0. Print 'I' then 'J'.
;  11. RECSIZ 1024, AH=28h CX=1 at RR=1 (byte 1024, pattern 'B'):
;      AL 0, CX 1. Print 'K'. The extended-FCB AH=28h/27h pair
;      follows on BND2.DAT.
;  12. Extended-FCB block I/O on BND2.DAT: AH=28h CX=1 then
;      AH=27h CX=1 read back. Print 'L'.
;  13. DTA at FFC0h, RECSIZ 128, AH=14h sequential read: no whole
;      record fits. AL 2, NR/extent reset to 0, DTA bytes untouched.
;      Print 'M'.
;  14. DTA at FF80h, RECSIZ 128, AH=14h sequential read: exactly
;      one record fits. AL 2, NR advances, byte 'A'. Print 'N'.
;  15. DTA at FF80h, AH=15h sequential write of record 1 ('Z'),
;      then read it back. AL 2 both, byte 'Z'. Print 'O'.
;  16. DTA at FFC0h, AH=15h sequential write of record 2: no whole
;      record fits. AL 2, NR reset to 0, DTA and PSP intact;
;      record 2 still reads 'A'. Print 'P'.
;  17. RECSIZ 2048, AH=21h random read at RR=1: full large record,
;      RR/extent/NR unchanged, first and last bytes zero (gap).
;      Print 'Q'.
;  18. RECSIZ 3000, AH=21h random read at RR=1: partial final
;      record (2376 bytes available). AL 3, data through the
;      'I'/'J' records, zero padding to the end of the record,
;      RR unchanged. Print 'R'.
;  19. DTA at FFC0h, RECSIZ 128, AH=21h random read at RR=2: no
;      whole record fits. AL 2, RR reset to 0, DTA untouched.
;      Print 'S'.
;  20. DTA at FFC0h, RECSIZ 128, AH=22h random write at RR=2: no
;      whole record fits. AL 2, RR reset to 0, DTA untouched.
;      record 2 still reads 'A'. Print 'T'.
;  21. RECSIZ 3000, AH=22h random write at RR=1 ('C'), read back,
;      then AH=28h CX=0 at RR=42 restores size 5376. Print 'U'.
;  22. RECSIZ 3000, AH=22h random write at RR=2 ('D', beyond EOF),
;      read back, then AH=28h CX=0 at RR=42 restores size 5376.
;      Print 'V'.
;  23. RECSIZ 128, AH=27h CX=0 at RR=5: no transfer. AL 0,
;      CX 0, RR and size unchanged, NR/extent derived from RR; at
;      RR=42 (EOF) AL is 1. Print 'W'.
;  24. RECSIZ 128, AH=28h CX=0 at RR=42: WRTEOF at current size.
;      AL 0, CX 0, RR and size unchanged. Print 'X'.
;  25. DTA at FFC0h, RECSIZ 128, AH=27h CX=2 at RR=2: trimmed to
;      zero. AL 2, CX 0, RR reset to 0, DTA untouched. Print 'Y'.
;  26. DTA at FFC0h, RECSIZ 128, AH=28h CX=2 at RR=2: trimmed to
;      zero. AL 2, CX 0, RR reset to 0; record 2 still reads 'A'.
;      Print 'Z'.
;  27. DTA at FFC0h, RECSIZ 128, AH=27h CX=512 at RR=0: trimmed
;      to zero. AL 2, CX 0, RR reset from 7 to 0. Print '0'.
;  28. DTA at dta, RECSIZ 128, AH=28h CX=512 at RR=0: only the
;      whole records that fit transfer. AL 2, CX and RR equal
;      (65536 - dta) / 128; record 0 still reads 'M'. Print '1'.
;  29. RECSIZ 3000, AH=27h CX=1 at RR=1: large record through the
;      block path. AL 0, CX 1, RR advances to 2. Print '2'.
;  30. RECSIZ 3000, AH=28h CX=1 at RR=1 ('N'), then read back.
;      AL 0, CX 1, RR 2, first and last bytes 'N'. Print '3'.
;
; Success prints 'KABCDEFGHIJKL MNOPQRSTUVWXYZ0123' in order and
; returns to the shell prompt. Any failure prints 'X' and
; terminates.

        org     0x100
        ; Keep the COM call stack below the high-DTA boundary. The FF80h
        ; read below intentionally writes through FFFFh, so the default
        ; stack at the top of the segment would overlap the transfer.
        mov     sp, 0xF000

start:
        ; AH=29h MAKEFCB: retain the source's token consumption and
        ; output contract for overlong names, wildcard expansion, and
        ; AL default/skip bits. MSDOS.ASM GETWORD/MUSTGETWORD keeps
        ; calling GETLET after CX reaches zero, so SI lands on the
        ; delimiter after the complete token, not after 8/3 bytes.
        mov     byte [parse_fcb], 3
        mov     si, parse_long
        mov     [parse_probe_start], si
        mov     di, parse_fcb
        mov     al, 0
        mov     ah, 0x29
        int     0x21
        mov     [parse_probe_si], si
        mov     [parse_probe_al], al
        mov     byte [parse_probe_case], 'L'
        call    print_parse_probe
        test    al, al
        jnz     fail_parse_long
        cmp     byte [si], '/'
        jne     fail_parse_si_long
        cmp     byte [parse_fcb], 0
        jne     fail_parse_long
        cmp     dword [parse_fcb+1], 0x44434241
        jne     fail_parse_long
        cmp     dword [parse_fcb+5], 0x48474645
        jne     fail_parse_long
        cmp     word [parse_fcb+9], 0x5958
        jne     fail_parse_long
        cmp     byte [parse_fcb+11], 'Z'
        jne     fail_parse_long
        cmp     byte [parse_fcb+12], 0
        jne     fail_parse_long
        cmp     byte [parse_fcb+15], 0
        jne     fail_parse_long
        ; '*' fills the rest of its field with '?' and is ambiguous;
        ; the extension token is still consumed through its delimiter.
        mov     si, parse_star
        mov     [parse_probe_start], si
        mov     di, parse_fcb
        xor     al, al
        mov     ah, 0x29
        int     0x21
        mov     [parse_probe_si], si
        mov     [parse_probe_al], al
        mov     byte [parse_probe_case], 'W'
        call    print_parse_probe
        cmp     al, 1
        jne     fail_parse_star
        cmp     si, parse_star_end
        jne     fail_parse_star
        cmp     dword [parse_fcb+1], 0x3F3F4241
        jne     fail_parse_star
        cmp     dword [parse_fcb+5], 0x3F3F3F3F
        jne     fail_parse_star
        cmp     word [parse_fcb+9], 0x4F54
        jne     fail_parse_star
        cmp     byte [parse_fcb+11], 'O'
        jne     fail_parse_star
        ; AL=0Fh skips one delimiter and defaults drive/name/extension.
        ; An empty name after the skipped delimiter preserves defaults.
        mov     byte [parse_fcb], 2
        mov     dword [parse_fcb+1], 0x4E414D45
        mov     dword [parse_fcb+5], 0x20202045
        mov     word [parse_fcb+9], 0x5854
        mov     byte [parse_fcb+11], 'T'
        mov     byte [parse_fcb+16], 0xA5
        mov     si, parse_skip
        mov     [parse_probe_start], si
        mov     di, parse_fcb
        mov     al, 0x0F
        mov     ah, 0x29
        int     0x21
        mov     [parse_probe_si], si
        mov     [parse_probe_al], al
        mov     byte [parse_probe_case], 'S'
        call    print_parse_probe
        test    al, al
        jnz     fail_parse_skip
        cmp     si, parse_skip_end
        jne     fail_parse_skip
        cmp     byte [parse_fcb], 2
        jne     fail_parse_skip
        cmp     dword [parse_fcb+1], 0x4E414D45
        jne     fail_parse_skip
        cmp     dword [parse_fcb+5], 0x20202045
        jne     fail_parse_skip
        cmp     word [parse_fcb+9], 0x5854
        jne     fail_parse_skip
        cmp     byte [parse_fcb+11], 'T'
        jne     fail_parse_skip
        cmp     byte [parse_fcb+12], 0
        jne     fail_parse_skip
        cmp     byte [parse_fcb+16], 0xA5
        jne     fail_parse_skip

        ; The AL bit-0 one-shot skip set excludes '.' and '/'. GETLET
        ; still treats both as terminators, so SI remains on each byte.
        mov     si, parse_dot
        mov     [parse_probe_start], si
        mov     di, parse_fcb
        mov     al, 1
        mov     ah, 0x29
        int     0x21
        mov     [parse_probe_si], si
        mov     [parse_probe_al], al
        mov     byte [parse_probe_case], 'D'
        call    print_parse_probe
        test    al, al
        jnz     fail_parse_skip
        cmp     si, parse_dot+1
        jne     fail_parse_skip
        mov     si, parse_slash
        mov     [parse_probe_start], si
        mov     di, parse_fcb
        mov     al, 1
        mov     ah, 0x29
        int     0x21
        mov     [parse_probe_si], si
        mov     [parse_probe_al], al
        mov     byte [parse_probe_case], 'R'
        call    print_parse_probe
        test    al, al
        jnz     fail_parse_skip
        cmp     si, parse_slash
        jne     fail_parse_skip

        ; K07. OPENDEV resets ordinary FCB state but preserves NR/RR.
        ; Check both initial open and reopen after close with new cursors.
        mov     byte [nul_fcb+12], 0xA5
        mov     byte [nul_fcb+32], 0xA5
        mov     word [nul_fcb+33], 0x5A3C
        mov     word [nul_fcb+14], 0x4321
        mov     word [nul_fcb+16], 0x8765
        mov     word [nul_fcb+18], 0x2468
        mov     word [nul_fcb+20], 0x1357
        mov     byte [nul_fcb+24], 0
        mov     word [nul_fcb+25], 0x1111
        mov     word [nul_fcb+27], 0x2222
        mov     word [nul_fcb+29], 0x3333
        mov     byte [nul_fcb+31], 0x44
        mov     dx, nul_fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail_nul_open
        call    check_nul_open
        mov     dx, nul_fcb
        mov     ah, 0x10
        int     0x21
        test    al, al
        jnz     fail_nul_reopen
        mov     byte [nul_fcb+32], 0x69
        mov     word [nul_fcb+33], 0xC247
        mov     word [nul_fcb+14], 0x1111
        mov     word [nul_fcb+16], 0x2222
        mov     byte [nul_fcb+24], 0
        mov     dx, nul_fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail_nul_reopen
        call    check_nul_reopen

        ; K07 NUL transfers. READDEV reports immediate EOF without
        ; changing the guarded DTA, while writes accept every byte.
        ; Check sequential and random calls plus both block paths,
        ; including zero-count block calls and their cursor results.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     byte [dta], 0xA5
        mov     byte [dta+512], 0x5A
        mov     byte [nul_fcb+12], 0
        mov     byte [nul_fcb+13], 0
        mov     byte [nul_fcb+32], 7
        mov     dx, nul_fcb
        mov     ah, 0x14
        int     0x21
        cmp     al, 1
        jne     fail_nul_seq_read
        cmp     byte [dta], 0xA5
        jne     fail_nul_seq_read
        cmp     byte [dta+512], 0x5A
        jne     fail_nul_seq_read
        cmp     byte [nul_fcb+32], 7
        jne     fail_nul_seq_read
        ; Reopen to restore the device bit after the EOF indication.
        mov     dx, nul_fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail_nul_seq_write
        mov     byte [nul_fcb+32], 9
        mov     dx, nul_fcb
        mov     ah, 0x15
        int     0x21
        test    al, al
        jnz     fail_nul_seq_write
        cmp     byte [nul_fcb+32], 10
        jne     fail_nul_seq_write

        ; Random read at RR=11: EOF, no data or cursor change.
        mov     byte [nul_fcb+32], 0x33
        mov     word [nul_fcb+33], 11
        mov     byte [dta], 0xA5
        mov     dx, nul_fcb
        mov     ah, 0x21
        int     0x21
        cmp     al, 1
        jne     fail_nul_rr_al
        cmp     byte [dta], 0xA5
        jne     fail_nul_rr_data
        cmp     byte [nul_fcb+32], 11
        jne     fail_nul_rr_nr
        cmp     word [nul_fcb+33], 11
        jne     fail_nul_rr_rr

        ; Random write leaves RR in place and reports success.
        mov     dx, nul_fcb
        mov     ah, 0x22
        int     0x21
        test    al, al
        jnz     fail_nul_rand_write
        cmp     byte [nul_fcb+32], 11
        jne     fail_nul_rand_write
        cmp     word [nul_fcb+33], 11
        jne     fail_nul_rand_write

        ; Block read at RR=11 likewise returns EOF with CX=0 and
        ; does not alter the caller's data or RR. CX=0 at RR=12
        ; is a no-op with success and unchanged RR.
        mov     word [nul_fcb+33], 11
        mov     byte [dta], 0xA5
        mov     dx, nul_fcb
        mov     cx, 2
        mov     ah, 0x27
        int     0x21
        cmp     al, 1
        jne     fail_nul_block_read
        test    cx, cx
        jnz     fail_nul_block_read
        cmp     byte [dta], 0xA5
        jne     fail_nul_block_read
        cmp     word [nul_fcb+33], 11
        jne     fail_nul_block_read
        mov     word [nul_fcb+33], 12
        mov     dx, nul_fcb
        mov     cx, 0
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail_nul_block_read
        test    cx, cx
        jnz     fail_nul_block_read
        cmp     word [nul_fcb+33], 12
        jne     fail_nul_block_read

        ; Block write accepts the requested count and advances RR;
        ; zero-count writes leave RR unchanged and return success.
        mov     word [nul_fcb+33], 20
        mov     dx, nul_fcb
        mov     cx, 2
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail_nul_block_write
        cmp     cx, 2
        jne     fail_nul_block_write
        cmp     word [nul_fcb+33], 22
        jne     fail_nul_block_write
        mov     dx, nul_fcb
        mov     cx, 0
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail_nul_block_write
        test    cx, cx
        jnz     fail_nul_block_write
        cmp     word [nul_fcb+33], 22
        jne     fail_nul_block_write
        ; Check numeric, valid and invalid drive specifiers. All
        ; retain FOO; the numeric case also checks SI on the slash.
        mov     si, parse_numeric_drive
        xor     bx, bx
.parse_drive_case:
        mov     di, parse_fcb
        xor     al, al
        mov     ah, 0x29
        push    bx
        int     0x21
        pop     bx
        mov     dl, [parse_drive_values+bx]
        cmp     byte [parse_fcb], dl
        jne     .parse_drive_value_fail
        mov     dl, [parse_drive_results+bx]
        cmp     al, dl
        jne     .parse_drive_result_fail
        cmp     dword [parse_fcb+1], 0x204F4F46
        jne     .parse_drive_name_fail
        inc     bx
        cmp     bx, 1
        jne     .next_drive
        cmp     si, parse_numeric_drive_end-1
        jne     .parse_drive_si_fail
.next_drive:
        inc     si
        cmp     bx, 3
        jb      .parse_drive_case
        jmp     .parse_drives_done
.parse_drive_value_fail:
        mov     dl, 'd'
        jmp     fail_parse_marker
.parse_drive_result_fail:
        mov     dl, 'a'
        jmp     fail_parse_marker
.parse_drive_name_fail:
        mov     dl, 'n'
        jmp     fail_parse_marker
.parse_drive_si_fail:
        mov     dl, 'i'
        jmp     fail_parse_marker

.parse_drives_done:

        ; Check all AL default/skip-bit combinations without markers.
        mov     byte [parse_fcb+16], 0xA5
        xor     bx, bx
.parse_flags:
        mov     byte [parse_fcb], 0x5A
        mov     byte [parse_fcb+1], 'A'
        mov     byte [parse_fcb+8], 'H'
        mov     byte [parse_fcb+9], 'X'
        mov     byte [parse_fcb+11], 'Z'
        mov     si, parse_empty
        mov     di, parse_fcb
        mov     al, bl
        mov     ah, 0x29
        push    bx
        int     0x21
        pop     bx
        test    al, al
        jnz     .parse_flags_fail
        test    bl, 2
        jz      .default_drive_zero
        cmp     byte [parse_fcb], 0x5A
        jne     .parse_flags_fail
        jmp     .default_name
.default_drive_zero:
        cmp     byte [parse_fcb], 0
        jne     .parse_flags_fail
.default_name:
        test    bl, 4
        jz      .default_name_blank
        cmp     byte [parse_fcb+1], 'A'
        jne     .parse_flags_fail
        cmp     byte [parse_fcb+8], 'H'
        jne     .parse_flags_fail
        jmp     .default_ext
.default_name_blank:
        cmp     byte [parse_fcb+1], ' '
        jne     .parse_flags_fail
        cmp     byte [parse_fcb+8], ' '
        jne     .parse_flags_fail
.default_ext:
        test    bl, 8
        jz      .default_ext_blank
        cmp     byte [parse_fcb+9], 'X'
        jne     .parse_flags_fail
        cmp     byte [parse_fcb+11], 'Z'
        jne     .parse_flags_fail
        jmp     .default_guard
.default_ext_blank:
        cmp     byte [parse_fcb+9], ' '
        jne     .parse_flags_fail
        cmp     byte [parse_fcb+11], ' '
        jne     .parse_flags_fail
.default_guard:
        cmp     byte [parse_fcb+16], 0xA5
        jne     .parse_flags_fail
        inc     bl
        cmp     bl, 16
        jb      .parse_flags
        jmp     .parse_flags_done
.parse_flags_fail:
        jmp     fail_parse_skip
.parse_flags_done:

        mov     ah, 0x02
        mov     dl, 'K'
        int     0x21

        ; Open BND.DAT through the FCB (drive byte 1 = A:). The
        ; open resets RECSIZ to 128, so the tests set RECSIZ after it.
        mov     dx, fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail
        ; Reopening an existing FCB preserves the caller's sequential
        ; and random record cursors in both the reference and the port.
        mov     byte [fcb+32], 0x35
        mov     word [fcb+33], 0x1234
        mov     dx, fcb
        mov     ah, 0x10
        int     0x21
        test    al, al
        jnz     fail
        mov     dx, fcb
        mov     ah, 0x0F
        int     0x21
        test    al, al
        jnz     fail
        cmp     byte [fcb+32], 0x35
        jne     fail
        cmp     word [fcb+33], 0x1234
        jne     fail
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
        mov     dl, ' '
        int     0x21
        ; 12b. A transfer ending exactly at the segment end moves every
        ; record, but SETUP's 16-bit add carries, so AL is 2. Check
        ; AH=21h/22h/27h/28h on record 0 (all 'A').
        mov     dx, 0xFF80
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+14], 128
        mov     word [fcb+33], 0
        mov     word [fcb+35], 0
        mov     byte [0xFF80], 0
        mov     byte [0xFFFF], 0
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     byte [0xFF80], 'A'
        jne     fail
        cmp     byte [0xFFFF], 'A'
        jne     fail
        cmp     word [fcb+33], 0
        jne     fail
        mov     dx, fcb
        mov     ah, 0x22
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     word [fcb+33], 0
        jne     fail
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x27
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     cx, 1
        jne     fail
        cmp     word [fcb+33], 1
        jne     fail
        mov     word [fcb+33], 0
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x28
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     cx, 1
        jne     fail
        cmp     word [fcb+33], 1
        jne     fail
        ; Step 13. Sequential read at FFC0h: no 128-byte record
        ; fits. AL 2, NR/extent reset to 0, DTA byte untouched.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     byte [0xFFC0], 0x5A
        mov     word [fcb+14], 128
        mov     word [fcb+33], 0
        mov     byte [fcb+12], 1
        mov     byte [fcb+13], 0
        mov     byte [fcb+32], 5
        mov     dx, fcb
        mov     ah, 0x14
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     byte [fcb+32], 0
        jne     fail
        cmp     byte [fcb+12], 0
        jne     fail
        cmp     byte [fcb+13], 0
        jne     fail
        cmp     byte [0xFFC0], 0x5A
        jne     fail
        mov     ah, 0x02
        mov     dl, 'M'
        int     0x21

        ; Step 14. Sequential read at FF80h: exactly one record
        ; fits. AL 2, NR advances to 1, byte 'A' (record 0 was
        ; written by step 1). The cursor is reset explicitly so
        ; the read starts at record 0 regardless of which cursor
        ; bytes earlier block calls left in the staged FCB.
        mov     dx, 0xFF80
        mov     ah, 0x1A
        int     0x21
        mov     byte [fcb+12], 0
        mov     byte [fcb+13], 0
        mov     byte [fcb+32], 0
        mov     byte [fcb+33], 0
        mov     dx, fcb
        mov     ah, 0x14
        int     0x21
        cmp     al, 2
        jne     fail14_al
        cmp     byte [fcb+32], 1
        jne     fail14_nr
        cmp     byte [0xFF80], 'A'
        jne     fail14_byte
        mov     ah, 0x02
        mov     dl, 'N'
        int     0x21

        ; Step 15. Sequential write of record 1 ('Z') at FF80h,
        ; then read it back. AL 2 both, byte 'Z'. The read-back
        ; first resets the cursor to record 1: the write advanced
        ; NR to 2, and the read-back must start at record 1.
        mov     di, 0xFF80
        mov     cx, 128
        mov     al, 'Z'
.fill_z: stosb
        loop    .fill_z
        mov     dx, fcb
        mov     ah, 0x15
        int     0x21
        cmp     al, 2
        jne     fail15_al
        cmp     byte [fcb+32], 2
        jne     fail15_nr
        mov     byte [fcb+32], 1
        mov     dx, fcb
        mov     ah, 0x14
        int     0x21
        cmp     al, 2
        jne     fail15_rdal
        cmp     byte [0xFF80], 'Z'
        jne     fail15_byte
        mov     ah, 0x02
        mov     dl, 'O'
        int     0x21

        ; Step 16. Sequential write of record 2 at FFC0h: no
        ; whole record fits. AL 2, NR reset to 0, DTA byte
        ; untouched; record 2 still reads 'A'. The cursor is
        ; set to record 2 first so the reset is observable.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     byte [0xFFC0], 0x5A
        mov     byte [fcb+12], 0
        mov     byte [fcb+13], 0
        mov     byte [fcb+32], 2
        mov     dx, fcb
        mov     ah, 0x15
        int     0x21
        cmp     al, 2
        jne     fail16_al
        cmp     byte [fcb+32], 0
        jne     fail16_nr
        cmp     byte [fcb+12], 0
        jne     fail16_ext
        cmp     byte [fcb+13], 0
        jne     fail16_ext
        cmp     byte [0xFFC0], 0x5A
        jne     fail16_byte
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     byte [fcb+32], 2
        mov     dx, fcb
        mov     ah, 0x14
        int     0x21
        test    al, al
        jnz     fail16_rdal
        cmp     byte [dta], 'A'
        jne     fail16_rdb
        mov     ah, 0x02
        mov     dl, 'P'
        int     0x21

        ; Step 17. Random read RECSIZ 2048 at RR=1: the record
        ; starts at byte 2048, inside the file (size 5376, so
        ; 2048..4095 is the zero-filled gap). AL 0, RR unchanged,
        ; first and last bytes zero.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+14], 2048
        mov     word [fcb+33], 1
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail
        cmp     word [fcb+33], 1
        jne     fail
        cmp     byte [dta], 0
        jne     fail
        cmp     byte [dta+2047], 0
        jne     fail
        mov     ah, 0x02
        mov     dl, 'Q'
        int     0x21

        ; Step 18. Random read RECSIZ 3000 at RR=1: the record
        ; starts at byte 3000, 2376 bytes remain (5376-3000).
        ; AL 3, 'I' head at offset 5120-3000=2120, 'J' at
        ; 5248-3000=2248, byte 2047 is zero (file byte 5047,
        ; gap), byte 2999 is zero padding, RR unchanged. Seed
        ; the record area with 'Q' first so a short read
        ; leaves a recognizable byte instead of a stale one.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 3000
        mov     al, 'Q'
.fill_q18: stosb
        loop    .fill_q18
        mov     word [fcb+14], 3000
        mov     word [fcb+33], 1
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        cmp     al, 3
        jne     fail18_al
        cmp     word [fcb+33], 1
        jne     fail18_rr
        cmp     byte [dta+2120], 'I'
        jne     fail18_i
        cmp     byte [dta+2248], 'J'
        jne     fail18_j
        cmp     byte [dta+2047], 0
        jne     fail18_gap
        cmp     byte [dta+2999], 0
        jne     fail18_pad
        mov     ah, 0x02
        mov     dl, 'R'
        int     0x21

        ; Step 18b. RECSIZ 5000 over the 376 bytes left at record 1:
        ; EOF falls inside the first 2,048-byte piece. Sequential,
        ; random and block reads report 3, zero the whole tail and
        ; keep their own cursor rules.
        call    fill_q5000
        mov     word [fcb+14], 5000
        mov     word [fcb+12], 0
        mov     byte [fcb+32], 1
        mov     dx, fcb
        mov     ah, 0x14
        int     0x21
        cmp     al, 3
        jne     fail
        cmp     byte [fcb+32], 2
        jne     fail
        call    check_tail
        call    fill_q5000
        mov     word [fcb+33], 1
        mov     word [fcb+35], 0
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        cmp     al, 3
        jne     fail
        cmp     word [fcb+33], 1
        jne     fail
        cmp     byte [fcb+32], 1
        jne     fail
        call    check_tail
        call    fill_q5000
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x27
        int     0x21
        cmp     al, 3
        jne     fail
        cmp     cx, 1
        jne     fail
        cmp     word [fcb+33], 2
        jne     fail
        call    check_tail

        ; Step 19. Random read at FFC0h: no 128-byte record
        ; fits. AL 2, RR reset to 0, DTA byte untouched.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     byte [0xFFC0], 0x5A
        mov     word [fcb+14], 128
        mov     word [fcb+33], 2
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     byte [fcb+32], 2
        mov     byte [fcb+12], 0
        mov     byte [fcb+13], 0
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        cmp     al, 2
        jne     fail19_al
        cmp     word [fcb+33], 0
        jne     fail19_rr
        cmp     byte [fcb+32], 0
        jne     fail19_nr
        cmp     byte [fcb+12], 0
        jne     fail19_ext
        cmp     byte [fcb+13], 0
        jne     fail19_ext
        cmp     byte [0xFFC0], 0x5A
        jne     fail19_byte
        mov     ah, 0x02
        mov     dl, 'S'
        int     0x21

        ; Step 20. Random write at FFC0h: no 128-byte record
        ; fits. AL 2, RR reset to 0, DTA byte untouched; record
        ; 2 still reads 'A'.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     byte [0xFFC0], 0x5A
        mov     word [fcb+14], 128
        mov     word [fcb+33], 2
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     byte [fcb+32], 2
        mov     byte [fcb+12], 0
        mov     byte [fcb+13], 0
        mov     dx, fcb
        mov     ah, 0x22
        int     0x21
        cmp     al, 2
        jne     fail20_al
        cmp     word [fcb+33], 0
        jne     fail20_rr
        cmp     byte [fcb+32], 0
        jne     fail20_nr
        cmp     byte [fcb+12], 0
        jne     fail20_ext
        cmp     byte [fcb+13], 0
        jne     fail20_ext
        cmp     byte [0xFFC0], 0x5A
        jne     fail20_byte
        ; A trimmed random write must not have changed FILSIZ either.
        cmp     word [fcb+16], 5376
        jne     fail20_filsiz
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+33], 2
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail
        cmp     byte [dta], 'A'
        jne     fail
        mov     ah, 0x02
        mov     dl, 'T'
        int     0x21

        ; Step 21. Random write RECSIZ 3000 at RR=1 ('C'), read
        ; back, then AH=28h CX=0 at RR=42 restores size 5376.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 3000
        mov     al, 'C'
.fill_c: stosb
        loop    .fill_c
        mov     word [fcb+14], 3000
        mov     word [fcb+33], 1
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     ah, 0x22
        int     0x21
        test    al, al
        jnz     fail
        cmp     word [fcb+33], 1
        jne     fail
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail
        cmp     byte [dta], 'C'
        jne     fail
        cmp     byte [dta+2999], 'C'
        jne     fail
        mov     word [fcb+14], 128
        mov     word [fcb+33], 42
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 0
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail21_wrteof
        cmp     word [fcb+16], 5376
        jne     fail21_size
        mov     ah, 0x02
        mov     dl, 'U'
        int     0x21

        ; Step 22. Random write RECSIZ 3000 at RR=2 ('D', beyond
        ; EOF), read back, then AH=28h CX=0 at RR=42 restores
        ; size 5376.
        mov     di, dta
        mov     cx, 3000
        mov     al, 'D'
.fill_d: stosb
        loop    .fill_d
        mov     word [fcb+14], 3000
        mov     word [fcb+33], 2
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     ah, 0x22
        int     0x21
        test    al, al
        jnz     fail
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail
        cmp     byte [dta], 'D'
        jne     fail
        cmp     byte [dta+2999], 'D'
        jne     fail
        mov     word [fcb+14], 128
        mov     word [fcb+33], 42
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 0
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail22_wrteof
        cmp     word [fcb+16], 5376
        jne     fail22_size
        mov     ah, 0x02
        mov     dl, 'V'
        int     0x21

        ; Step 23. RECSIZ 128, AH=27h CX=0 at RR=5: distinct
        ; transfer. AL 0, CX 0, RR and size unchanged.
        mov     word [fcb+14], 128
        mov     word [fcb+33], 5
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 0
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+33], 5
        jne     fail
        cmp     word [fcb+16], 5376
        jne     fail
        mov     ah, 0x02
        mov     dl, 'W'
        int     0x21

        ; A zero count still rederives NR/extent from RR, and reports
        ; 1 when RR is at or past EOF (LOAD's check).
        mov     byte [fcb+32], 9
        mov     word [fcb+12], 1
        xor     cx, cx
        mov     bl, 0x27
        call    io
        jne     fail
        cmp     byte [fcb+32], 5
        jne     fail
        cmp     word [fcb+12], 0
        jne     fail
        mov     word [fcb+33], 42
        xor     cx, cx
        mov     bl, 0x27
        call    io
        cmp     al, 1
        jne     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+33], 42
        jne     fail
        cmp     byte [fcb+32], 42
        jne     fail

        ; Step 24. RECSIZ 128, AH=28h CX=0 at RR=42: WRTEOF at
        ; current size. AL 0, CX 0, RR and size unchanged.
        mov     word [fcb+33], 42
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 0
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+33], 42
        jne     fail
        cmp     word [fcb+16], 5376
        jne     fail
        mov     ah, 0x02
        mov     dl, 'X'
        int     0x21

        ; Step 25. DTA at FFC0h, AH=27h CX=2 at RR=2: trimmed
        ; to zero. AL 2, CX 0, RR reset to 0, DTA byte untouched.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     byte [0xFFC0], 0x5A
        mov     word [fcb+33], 2
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x27
        int     0x21
        cmp     al, 2
        jne     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+33], 0
        jne     fail
        cmp     byte [0xFFC0], 0x5A
        jne     fail
        mov     ah, 0x02
        mov     dl, 'Y'
        int     0x21

        ; Step 26. DTA at FFC0h, AH=28h CX=2 at RR=2: trimmed
        ; to zero. AL 2, CX 0, RR reset to 0; record 2 still
        ; reads 'A'.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     byte [0xFFC0], 0x5A
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x28
        int     0x21
        cmp     al, 2
        jne     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+33], 0
        jne     fail
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+33], 2
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail
        cmp     byte [dta], 'A'
        jne     fail
        mov     ah, 0x02
        mov     dl, 'Z'
        int     0x21

        ; Step 27. DTA at FFC0h, AH=27h CX=512 at RR=0: trimmed
        ; to zero. AL 2, CX 0, RR reset from 7 to 0.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb+33], 7
        mov     dx, fcb
        mov     cx, 512
        mov     ah, 0x27
        int     0x21
        cmp     al, 2
        jne     fail
        test    cx, cx
        jnz     fail
        cmp     word [fcb+33], 0
        jne     fail
        mov     ah, 0x02
        mov     dl, '0'
        int     0x21

        ; Step 28. DTA at dta, AH=28h CX=512 at RR=0: only the
        ; whole records that fit transfer. AL 2, CX and RR
        ; equal (65536 - dta) / 128; record 0 still reads 'M'.
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        mov     di, dta
        mov     cx, 1024
        mov     al, 'M'
.fill_m: stosb
        loop    .fill_m
        mov     word [fcb+33], 0
        mov     dx, fcb
        mov     cx, 512
        mov     ah, 0x28
        int     0x21
        cmp     al, 2
        jne     fail28_al
        mov     ax, 0
        sub     ax, dta
        shr     ax, 7
        cmp     cx, ax
        jne     fail28_cx
        cmp     word [fcb+33], ax
        jne     fail28_rr
        mov     word [fcb+33], 0
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail28_ral
        cmp     byte [dta], 'M'
        jne     fail28_byte
        mov     ah, 0x02
        mov     dl, '1'
        int     0x21

        ; Step 29. RECSIZ 3000, AH=27h CX=1 at RR=1: large
        ; record through the block path. AL 0, CX 1, RR
        ; advances to 2.
        mov     word [fcb+14], 3000
        mov     word [fcb+33], 1
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x27
        int     0x21
        test    al, al
        jnz     fail29_al
        cmp     cx, 1
        jne     fail29_cx
        cmp     word [fcb+33], 2
        jne     fail29_rr
        mov     ah, 0x02
        mov     dl, '2'
        int     0x21

        ; Step 30. RECSIZ 3000, AH=28h CX=1 at RR=1 ('N'), then
        ; read back. AL 0, CX 1, RR 2, first and last bytes 'N'.
        mov     di, dta
        mov     cx, 3000
        mov     al, 'N'
.fill_n: stosb
        loop    .fill_n
        mov     word [fcb+33], 1
        mov     byte [fcb+35], 0
        mov     byte [fcb+36], 0
        mov     dx, fcb
        mov     cx, 1
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail30_wal
        cmp     cx, 1
        jne     fail30_wcx
        cmp     word [fcb+33], 2
        jne     fail30_wrr
        mov     word [fcb+33], 1
        mov     dx, fcb
        mov     ah, 0x21
        int     0x21
        test    al, al
        jnz     fail30_ral
        cmp     byte [dta], 'N'
        jne     fail30_first
        cmp     byte [dta+2999], 'N'
        jne     fail30_last
        mov     ah, 0x02
        mov     dl, '3'
        int     0x21
        ; Step 31. 512 records of 128 bytes at DTA offset zero of a
        ; free segment: SETUP limits the room to 65,535 bytes, so 511
        ; records move. AL 2, CX and RR 511, for write and read.
        mov     ax, ds
        add     ax, 0x1000
        mov     es, ax
        xor     di, di
        mov     cx, 0x8000
        mov     ax, 'OO'
        rep     stosw
        push    ds
        push    es
        pop     ds
        xor     dx, dx
        mov     ah, 0x1A
        int     0x21
        pop     ds
        mov     word [fcb+14], 128
        mov     word [fcb+33], 0
        mov     word [fcb+35], 0
        mov     dx, fcb
        mov     cx, 512
        mov     ah, 0x28
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     cx, 511
        jne     fail
        cmp     word [fcb+33], 511
        jne     fail
        cmp     word [fcb+16], 511 * 128
        jne     fail
        cmp     word [fcb+18], 0
        jne     fail
        mov     ax, ds
        add     ax, 0x1000
        mov     es, ax
        xor     di, di
        mov     cx, 0x8000
        xor     ax, ax
        rep     stosw
        mov     word [fcb+33], 0
        mov     dx, fcb
        mov     cx, 512
        mov     ah, 0x27
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     cx, 511
        jne     fail
        cmp     word [fcb+33], 511
        jne     fail
        mov     ax, ds
        add     ax, 0x1000
        mov     es, ax
        cmp     byte [es:0], 'O'
        jne     fail
        cmp     byte [es:511 * 128 - 1], 'O'
        jne     fail
        cmp     byte [es:511 * 128], 0
        jne     fail
        mov     ax, ds
        mov     es, ax
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        ; Step 31b. EOF on both a 2,048-byte piece and a cluster
        ; boundary: truncate to 5120, then RECSIZ 3072 at record 1
        ; has 2048 bytes left. AL 3 and a zeroed tail.
        mov     word [fcb+14], 128
        mov     word [fcb+33], 40
        xor     cx, cx
        mov     bl, 0x28
        call    io
        jne     fail
        mov     word [fcb+14], 3072
        call    fill_q5000
        mov     word [fcb+12], 0
        mov     byte [fcb+32], 1
        mov     bl, 0x14
        call    io
        cmp     al, 3
        jne     fail
        cmp     byte [fcb+32], 2
        jne     fail
        call    check_edge
        call    fill_q5000
        mov     word [fcb+33], 1
        mov     bl, 0x21
        call    io
        cmp     al, 3
        jne     fail
        call    check_edge
        call    fill_q5000
        mov     cx, 1
        mov     bl, 0x27
        call    io
        cmp     al, 3
        jne     fail
        cmp     word [fcb+33], 2
        jne     fail
        call    check_edge
        ; Step 31c. RECSIZ 4096 writes beyond EOF: every first
        ; piece ends on a cluster boundary, so the second piece has
        ; to extend the chain.
        mov     di, dta
        mov     cx, 4096
        mov     al, 'W'
        rep     stosb
        mov     word [fcb+14], 4096
        mov     word [fcb+33], 2
        mov     bl, 0x22
        call    io
        jne     fail
        cmp     word [fcb+16], 12288
        jne     fail
        mov     cx, 1
        mov     word [fcb+33], 3
        mov     bl, 0x28
        call    io
        jne     fail
        cmp     word [fcb+16], 16384
        jne     fail
        mov     byte [fcb+32], 4
        mov     bl, 0x15
        call    io
        jne     fail
        cmp     word [fcb+16], 20480
        jne     fail
        mov     byte [dta+4095], 0
        mov     word [fcb+33], 4
        mov     bl, 0x21
        call    io
        jne     fail
        cmp     byte [dta+4095], 'W'
        jne     fail
        ; Step 31d. The same NOROOM rule through the extended FCB.
        mov     dx, 0xFFC0
        mov     ah, 0x1A
        int     0x21
        mov     word [fcb_ext+7+33], 3
        mov     dx, fcb_ext
        mov     ah, 0x21
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     word [fcb_ext+7+33], 0
        jne     fail
        mov     byte [fcb_ext+7+32], 5
        mov     dx, fcb_ext
        mov     ah, 0x14
        int     0x21
        cmp     al, 2
        jne     fail
        cmp     byte [fcb_ext+7+32], 0
        jne     fail
        mov     dx, dta
        mov     ah, 0x1A
        int     0x21
        ; Step 32. Leave persisted evidence for the host: truncate to
        ; 2048 bytes, then write two records at RR=40. The gap
        ; must keep the data its clusters held earlier.
        mov     word [fcb+14], 128
        mov     word [fcb+33], 16
        mov     word [fcb+35], 0
        mov     dx, fcb
        mov     cx, 0
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     word [fcb+16], 2048
        jne     fail
        mov     di, dta
        mov     cx, 128
        mov     al, 'I'
        rep     stosb
        mov     cx, 128
        mov     al, 'J'
        rep     stosb
        mov     word [fcb+33], 40
        mov     dx, fcb
        mov     cx, 2
        mov     ah, 0x28
        int     0x21
        test    al, al
        jnz     fail
        cmp     cx, 2
        jne     fail
        cmp     word [fcb+16], 5376
        jne     fail
        ; Emit a space so the harness line matches the expected
        ; 'KABCDEFGHIJKL MNOPQRSTUVWXYZ0123 then A:dir' form.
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

fill_q5000:
        mov     di, dta
        mov     cx, 5000
        mov     al, 'Q'
        rep     stosb
        ret
; File bytes 5000..5375 at DTA 0..375, zeros through byte 4999.
check_tail:
        cmp     byte [dta+120], 'I'
        jne     fail
        cmp     byte [dta+248], 'J'
        jne     fail
        cmp     byte [dta+376], 0
        jne     fail
        cmp     byte [dta+2048], 0
        jne     fail
        cmp     byte [dta+4999], 0
        jne     fail
        ret

; INT 21h function BL on the FCB; ZF set when AL is zero.
io:     mov     word [fcb+35], 0
        mov     dx, fcb
        mov     ah, bl
        int     0x21
        test    al, al
        ret
check_edge:
        cmp     byte [dta], 'O'
        jne     fail
        cmp     byte [dta+2047], 'O'
        jne     fail
        cmp     byte [dta+2048], 0
        jne     fail
        cmp     byte [dta+3071], 0
        jne     fail
        ret
fail_nul_seq_write:
        mov     ah, 0x02
        mov     dl, 'w'
        int     0x21
        jmp     fail
fail_nul_rr_al:
        mov     ah, 0x02
        mov     dl, '1'
        int     0x21
        jmp     fail
fail_nul_rr_data:
        mov     ah, 0x02
        mov     dl, '2'
        int     0x21
        jmp     fail
fail_nul_rr_nr:
        mov     ah, 0x02
        mov     dl, '3'
        int     0x21
        jmp     fail
fail_nul_rr_rr:
        mov     ah, 0x02
        mov     dl, '4'
        int     0x21
        jmp     fail
fail_nul_rand_read:
        mov     ah, 0x02
        mov     dl, 'r'
        int     0x21
        jmp     fail
fail_nul_rand_write:
        mov     ah, 0x02
        mov     dl, 's'
        int     0x21
        jmp     fail
fail_nul_block_read:
        mov     ah, 0x02
        mov     dl, 'b'
        int     0x21
        jmp     fail
fail_nul_block_write:
        mov     ah, 0x02
        mov     dl, 'c'
        int     0x21
        jmp     fail
fail_nul_transfer:
        mov     ah, 0x02
        mov     dl, 't'
        int     0x21
        jmp     fail
fail_nul_seq_read:
        mov     ah, 0x02
        mov     dl, 'n'
        int     0x21
        jmp     fail
fail_nul_open:
        mov     ah, 0x02
        mov     dl, 'o'
        int     0x21
        jmp     fail
fail_nul_reopen:
        mov     ah, 0x02
fail_parse_si_long:
        mov     dl, 'i'
        jmp     fail_parse_marker
fail_parse_long:
        mov     dl, 'l'
        jmp     fail_parse_marker
fail_parse_star:
        mov     dl, 'w'
        jmp     fail_parse_marker
fail_parse_skip:
        mov     dl, 's'
fail_parse_marker:
        mov     ah, 0x02
        int     0x21
        jmp     fail
        mov     dl, 'p'
        int     0x21
        jmp     fail
fail:
        mov     ah, 0x02
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang2: jmp     .hang2

fail14_al:
        mov     ah, 0x02
        mov     dl, 'a'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_a: jmp     .hang_a
fail14_nr:
        mov     ah, 0x02
        mov     dl, 'b'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_b: jmp     .hang_b
fail14_byte:
        mov     ah, 0x02
        mov     dl, 'c'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_c: jmp     .hang_c
fail15_al:
        mov     ah, 0x02
        mov     dl, 'd'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_d: jmp     .hang_d
fail15_nr:
        mov     ah, 0x02
        mov     dl, 'e'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_e: jmp     .hang_e
fail15_rdal:
        mov     ah, 0x02
        mov     dl, 'f'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_f: jmp     .hang_f
fail15_byte:
        mov     ah, 0x02
        mov     dl, 'g'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_g: jmp     .hang_g
fail16_al:
        mov     ah, 0x02
        mov     dl, 'h'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_h: jmp     .hang_h
fail16_nr:
        mov     ah, 0x02
        mov     dl, 'i'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_i: jmp     .hang_i
fail16_ext:
        mov     ah, 0x02
        mov     dl, 'j'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_j: jmp     .hang_j
fail16_byte:
        mov     ah, 0x02
        mov     dl, 'k'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_k: jmp     .hang_k
fail16_rdal:
        mov     ah, 0x02
        mov     dl, 'l'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_l: jmp     .hang_l
fail16_rdb:
        mov     ah, 0x02
        mov     dl, 'm'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_m: jmp     .hang_m
fail18_al:
        mov     ah, 0x02
        mov     dl, 'n'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_n: jmp     .hang_n
fail18_rr:
        mov     ah, 0x02
        mov     dl, 'o'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_o: jmp     .hang_o
fail18_i:
        mov     ah, 0x02
        mov     dl, 'p'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_p: jmp     .hang_p
fail18_j:
        mov     ah, 0x02
        mov     dl, 'q'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_q: jmp     .hang_q
fail18_gap:
        mov     ah, 0x02
        mov     dl, 'r'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_r: jmp     .hang_r
fail18_pad:
        mov     ah, 0x02
        mov     dl, 's'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_s: jmp     .hang_s
fail19_al:
        mov     ah, 0x02
        mov     dl, 't'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_t: jmp     .hang_t
fail19_rr:
        mov     ah, 0x02
        mov     dl, 'u'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_u: jmp     .hang_u
fail19_nr:
        mov     ah, 0x02
        mov     dl, 'v'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_v: jmp     .hang_v
fail19_ext:
        mov     ah, 0x02
        mov     dl, 'w'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_w: jmp     .hang_w
fail19_byte:
        mov     ah, 0x02
        mov     dl, 'x'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_x: jmp     .hang_x
fail20_al:
        mov     ah, 0x02
        mov     dl, 'y'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_y: jmp     .hang_y
fail20_rr:
        mov     ah, 0x02
        mov     dl, 'z'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_z: jmp     .hang_z
fail20_nr:
        mov     ah, 0x02
        mov     dl, '0'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_0: jmp     .hang_0
fail20_ext:
        mov     ah, 0x02
        mov     dl, '1'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_1: jmp     .hang_1
fail20_byte:
        mov     ah, 0x02
        mov     dl, '2'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_2: jmp     .hang_2
fail20_filsiz:
        mov     ah, 0x02
        mov     dl, '3'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_3: jmp     .hang_3
fail21_wrteof:
        mov     ah, 0x02
        mov     dl, '4'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_4: jmp     .hang_4
fail21_size:
        mov     ah, 0x02
        mov     dl, '5'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_5: jmp     .hang_5
fail22_wrteof:
        mov     ah, 0x02
        mov     dl, '6'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_6: jmp     .hang_6
fail22_size:
        mov     ah, 0x02
        mov     dl, '7'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_7: jmp     .hang_7
fail28_al:
        mov     ah, 0x02
        mov     dl, '!'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_28a: jmp     .hang_28a
fail28_cx:
        mov     ah, 0x02
        mov     dl, '@'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_28b: jmp     .hang_28b
fail28_rr:
        mov     ah, 0x02
        mov     dl, '#'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_28c: jmp     .hang_28c
fail28_ral:
        mov     ah, 0x02
        mov     dl, '$'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_28d: jmp     .hang_28d
fail28_byte:
        mov     ah, 0x02
        mov     dl, '%'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_28e: jmp     .hang_28e
fail29_al:
        mov     ah, 0x02
        mov     dl, '8'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_8: jmp     .hang_8
fail29_cx:
        mov     ah, 0x02
        mov     dl, '9'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_9: jmp     .hang_9
fail29_rr:
        mov     ah, 0x02
        mov     dl, 'a'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_a2: jmp     .hang_a2
fail30_wal:
        mov     ah, 0x02
        mov     dl, 'b'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_b2: jmp     .hang_b2
fail30_wcx:
        mov     ah, 0x02
        mov     dl, 'c'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_c2: jmp     .hang_c2
fail30_wrr:
        mov     ah, 0x02
        mov     dl, 'd'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_d2: jmp     .hang_d2
fail30_ral:
        mov     ah, 0x02
        mov     dl, 'e'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_e2: jmp     .hang_e2
fail30_first:
        mov     ah, 0x02
        mov     dl, 'f'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_f2: jmp     .hang_f2
fail30_last:
        mov     ah, 0x02
        mov     dl, 'g'
        int     0x21
        mov     dl, 'X'
        int     0x21
        mov     ah, 0x00
        int     0x21
.hang_g2: jmp     .hang_g2

check_nul_open:
        cmp     byte [nul_fcb+12], 0xA5
        jne     fail_nul_open
        cmp     byte [nul_fcb+13], 0
        jne     fail_nul_open
        cmp     word [nul_fcb+14], 128
        jne     fail_nul_open
        cmp     word [nul_fcb+16], 0
        jne     fail_nul_open
        cmp     word [nul_fcb+18], 0
        jne     fail_nul_open
        cmp     byte [nul_fcb+24], 0xFD
        jne     fail_nul_open
        cmp     byte [nul_fcb+32], 0xA5
        jne     fail_nul_open
        cmp     word [nul_fcb+25], 0x1111
        jne     fail_nul_open
        cmp     word [nul_fcb+27], 0x2222
        jne     fail_nul_open
        cmp     word [nul_fcb+29], 0x3333
        jne     fail_nul_open
        cmp     byte [nul_fcb+31], 0x44
        jne     fail_nul_open
        cmp     word [nul_fcb+33], 0x5A3C
        jne     fail_nul_open
        ret

; Print observed AH=29h outputs as case, SI-input displacement, AL, and all FCB bytes.
print_parse_probe:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        mov     ah, 0x02
        mov     dl, [parse_probe_case]
        int     0x21
        mov     ax, [parse_probe_si]
        sub     ax, [parse_probe_start]
        call    print_hex_word
        mov     al, [parse_probe_al]
        xor     ah, ah
        call    print_hex_byte
        mov     si, parse_fcb
        mov     cx, 16
.fcb:
        lodsb
        xor     ah, ah
        call    print_hex_byte
        loop    .fcb
        mov     dl, 10
        mov     ah, 0x02
        int     0x21
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

print_hex_word:
        push    ax
        mov     al, ah
        call    print_hex_byte
        pop     ax
print_hex_byte:
        push    ax
        push    bx
        mov     bl, al
        shr     al, 4
        call    print_hex_digit
        mov     al, bl
        and     al, 0x0F
        call    print_hex_digit
        pop     bx
        pop     ax
        ret
print_hex_digit:
        and     al, 0x0F
        add     al, '0'
        cmp     al, '9'
        jbe     .digit
        add     al, 7
.digit:
        mov     dl, al
        mov     ah, 0x02
        int     0x21
        ret

check_nul_reopen:
        cmp     byte [nul_fcb+32], 0x69
        jne     fail_nul_reopen
        cmp     word [nul_fcb+33], 0xC247
        jne     fail_nul_reopen
        cmp     word [nul_fcb+14], 128
        jne     fail_nul_reopen
        cmp     word [nul_fcb+16], 0
        jne     fail_nul_reopen
        cmp     byte [nul_fcb+24], 0xFD
        jne     fail_nul_reopen
        ret

parse_probe_case: db 0
parse_probe_start: dw 0
parse_probe_si: dw 0
parse_probe_al: db 0

parse_fcb:
        times   17 db 0
parse_drive_values:
        db      0xF1, 1, 26
parse_drive_results:
        db      0xFF, 0, 0xFF
parse_numeric_drive:
        db      '1:FOO/'
parse_numeric_drive_end:
parse_valid_drive:
        db      'A:FOO/'
parse_valid_drive_end:
parse_invalid_drive:
        db      'Z:FOO/'
parse_invalid_drive_end:
parse_empty:
        db      0
parse_long:
        db      'ABCDEFGHIJKL.XYZLONG'
parse_long_end:
        db      '/'
parse_dot:
        db      '.'
parse_slash:
        db      '/'
parse_star:
        db      'AB*.TOOL'
parse_star_end:
        db      '/'
parse_skip:
        db      ','
parse_skip_end:


nul_fcb:
        db      0, 'NUL        '
        times   25 db 0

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
