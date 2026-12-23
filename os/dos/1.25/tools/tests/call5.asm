; CALL 5 regression fixture for the production DOS 1.25 kernel.
;
; A COM program launched from the standalone COMMAND shell. Every
; CALL 5 goes through the PSP long call at PSP:0005 (9A C0 00 00
; 00), which reaches the kernel's 0000:00C0 entry. Each sub-check
; records SP before the call and verifies it after, then prints one
; marker through INT 21h AH=02h (which also proves INT 21h itself
; still works after the call):
;
;   9  CL=09h: AH is loaded with 09h and DS:DX points at msg9. The
;      kernel routes the call to INT 21h AH=09h, which prints the
;      '$'-terminated string "C5-09$" on the prompt line. The
;      marker is the string itself; a wrong AH, DS or DX prints
;      something else or nothing.
;   2  CL=24h: DS:DX points at an FCB with extent 2, NR 7 and
;      RECSIZ 30. AH is loaded with 24h (SETRNDREC). After the
;      call the FCB random record at [33..35] must be 263
;      (2*128 + 7) and [36] must be 0, because
;      fcb_set_random_record always writes [33..35] and writes
;      [36] only when RECSIZ is below 64, and (263 >> 24) = 0.
;      The marker '2' prints only if [33..35] == 263 and
;      [36] == 0. The poisoned 0xA5 bytes catch a call that
;      writes nothing at all.
;   5  CL=25h: above MAXCALL=24h. The entry must return AL=0
;      with the stack intact and no side effect. AH is loaded
;      with 0xFF so that an implementation that dispatched on
;      AH instead of CL, or that left AL untouched, fails the
;      AL==0 check. The marker '5' prints only if AL==0 and
;      SP is unchanged.
;
; Success prints the sequence "C5-0925" glued to the next
; prompt; any failure prints '!' and terminates. Termination is
; INT 21h AH=00h so the shell re-prompts for the DIR check.
;
; Note on the FCB: dispatch21 stages DS:DX through fcb_stage_in
; (37 bytes) and, for AH=24h, copies bytes [33..36] back to the
; caller's FCB with far_copy_to_seg(r.ds, r.dx + prefix + 33, ...).
; The caller's FCB therefore must be at least 37 bytes and the
; extent/NR fields are read from the staged copy, so the fixture
; sets them before the call and reads [33..36] after it.

        org     0x100

start:
        ; --- 9: CL=09h prints msg9 through INT 21h AH=09h ---
        mov     [saved_sp], sp
        mov     ax, cs
        mov     ds, ax
        mov     dx, msg9
        mov     ah, 9
        mov     cl, 9
        call    5
        cmp     sp, [saved_sp]
        jne     .fail

        ; --- 2: CL=24h SETRNDREC ---
        mov     [saved_sp], sp
        mov     ax, cs
        mov     ds, ax
        mov     dx, fcb
        mov     ah, 0x24
        mov     cl, 0x24
        call    5
        cmp     sp, [saved_sp]
        jne     .fail
        cmp     word [fcb+33], 263
        jne     .fail
        cmp     byte [fcb+35], 0
        jne     .fail
        cmp     byte [fcb+36], 0
        jne     .fail
        mov     ah, 2
        mov     dl, '2'
        int     21h

        ; --- 5: CL=25h rejected (AL=0, stack intact) ---
        mov     [saved_sp], sp
        mov     ah, 0xFF
        mov     cl, 0x25
        call    5
        cmp     al, 0
        jne     .fail
        cmp     sp, [saved_sp]
        jne     .fail
        mov     ah, 2
        mov     dl, '5'
        int     21h

        mov     ah, 0
        int     21h
.fail:
        mov     ah, 2
        mov     dl, '!'
        int     21h
        mov     ah, 0
        int     21h
        jmp     $

msg9:   db 'C5-09$'

saved_sp: dw 0
; FCB: drive 0 (current), name "CALL5  " (unused by SETRNDREC),
; extent 2 at [12..13], RECSIZ 30 at [14..15], NR 7 at [32].
; [33..36] are poisoned so a call that writes nothing is caught;
; [36] is 0xA5 to distinguish "not written" from "written 0".
fcb:    db 0, 'CALL5   ', '   '
        dw 2
        dw 30
        times 16 db 0
        db 7
        dd 0xA5A5A5A5
