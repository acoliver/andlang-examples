; Test fixture: live write-protected-media critical-error dispatch.
; COM program, loads at PSP:100h with CS=DS=ES=SS=PSP.
;
; The harness mounts the disposable copy with QEMU readonly=on, so
; every BIOS disk write fails. This fixture is the only program
; that can exercise the live path: INT 26h -> abs_disk_work ->
; disk_write_lba -> disk_write (int 13h AH=03h) -> critical_error
; -> INT 24h. A synthetic INT 24h (as in crit24.asm) never touches
; the disk layer; this one really writes, and the write really
; fails, so the handler must be reached through the kernel's own
; error path.
;
; Phases (each prints one marker through INT 21h AH=02h):
;
;   1. Install a far INT 24h handler through INT 21h AH=25h
;      AL=24h. The handler records the incoming AH (error class)
;      and AL (drive) into [seen_ah]/[seen_al], counts calls in
;      [calls], and returns AL per [mode]:
;        mode 1 -> AL=1 (FAIL): disk_write_lba returns the int 13h
;                  status, abs_disk_work returns it, the INT 26h
;                  entry sets CF. The fixture checks CF is set,
;                  that exactly one call arrived, and that the
;                  class/drive pair is the write class for LBA
;                  2000 on drive 0 (see below). Mark 'F'.
;        mode 2 -> AL=2 (ABORT): the second INT 26h write must
;                  take disk_write_lba's ERR_ABORT branch and
;                  abort_to_shell, which far-jumps to the child's
;                  PSP[10..13] terminate address. The fixture
;                  never regains control after the second write;
;                  the shell re-prompts instead. Mark 'A' is
;                  printed only if the abort path unexpectedly
;                  returns, which is a failure.
;
;   2. After the first (FAIL) write the fixture verifies the
;      class it saw: critical_error computes class from the
;      DPB: LBA 2000 >= firrec (33) so region 3, shifted left
;      and ORed with 1 for a write -> AH = 0x07, AL = 0.
;      Then it verifies the handler was called exactly once
;      (the FAIL path does not re-attempt). Mark 'C' if the
;      class/drive pair is 07/00 and [calls] == 1, '!' else.
;
;   3. Switch [mode] to 2 and issue a second INT 26h write to
;      the same sector. The handler returns AL=2; the fixture
;      must not reach the code after the INT 26h. Reaching it
;      means the ABORT was not honoured and prints '!'.
;
; The second write's abort is also what proves the shell
; regained control: the harness then types DIR and asserts
; CRITMEDIA.COM is listed and the final prompt is a fresh A>.
;
; Observable result on the VGA text screen: "F C" glued to the
; prompt line, then a fresh "A> " (after the abort), then a DIR
; listing containing CRITMEDIA.COM.

        bits 16
        org 0x100

start:
        ; Install the custom INT 24h handler (INT 21h AH=25h, AL=24h).
        mov     ax, cs
        mov     ds, ax
        mov     dx, crit_handler
        mov     ax, 0x2524
        int     0x21
        mov     byte [mode], 1

        ; Fill a 512-byte buffer at PSP:400h with 0x5A.
        mov     di, 0x400
        mov     al, 0x5A
        mov     cx, 512
        rep     stosb

        ; First write: LBA 2000, 1 sector, drive 0. The BIOS write
        ; must fail (readonly=on); the handler returns AL=1 (FAIL),
        ; so INT 26h must return with CF set.
        mov     ax, 0
        mov     bx, 0x400
        mov     cx, 1
        mov     dx, 2000
        int     0x26
        jc      .cf_ok
        jmp     .fail
.cf_ok:
        ; Handler must have seen exactly one call, with AH=0x07
        ; (region 3 << 1 | write) and AL=0 (drive 0).
        cmp     byte [calls], 1
        jne     .fail
        cmp     byte [seen_ah], 0x07
        jne     .fail
        cmp     byte [seen_al], 0
        jne     .fail
        mov     ah, 0x02
        mov     dl, 'F'
        int     0x21
        mov     ah, 0x02
        mov     dl, ' '
        int     0x21
        mov     ah, 0x02
        mov     dl, 'C'
        int     0x21

        ; Second write: same sector, handler now returns AL=2
        ; (ABORT). disk_write_lba must abort_to_shell; this
        ; INT 26h must never return.
        mov     byte [mode], 2
        mov     ax, 0
        mov     bx, 0x400
        mov     cx, 1
        mov     dx, 2000
        int     0x26
        ; Reached only if the ABORT was not honoured.
        jmp     .fail

.fail:
        mov     ah, 0x02
        mov     dl, '!'
        int     0x21
        mov     ah, 0x00
        int     0x21
        jmp     $

; INT 24h handler: record the incoming AH (error class) and AL
; (drive), count the call, and return AL per [mode]:
;   mode 1 -> AL=1 (FAIL)
;   mode 2 -> AL=2 (ABORT)
; AH is left untouched, exactly as a DOS INT 24h handler must
; do. DS is switched to CS for the near stores and restored
; before iret so the interrupted program's DS is preserved.
crit_handler:
        push    ds
        push    cs
        pop     ds
        mov     [seen_ah], ah
        mov     [seen_al], al
        inc     byte [calls]
        ; The mode byte must be read through CS, not DS: pop ds
        ; restores the interrupted program's DS, which int86x may
        ; have left pointing at the kernel segment, so a plain
        ; [mode] read after the restore can load garbage and take
        ; the wrong return branch. Reading [cs:mode] is immune.
        cmp     byte [cs:mode], 2
        jne     .fail_mode
        pop     ds
        mov     al, 2
        iret
.fail_mode:
        pop     ds
        mov     al, 1
        iret

mode:    db 0
calls:   db 0
seen_ah: db 0
seen_al: db 0
