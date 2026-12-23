; Test fixture: INT 24h critical-error dispatch (retry / fail / abort).
; COM program, loads at PSP:100h with DS=ES=PSP.
;
; Three phases, each prints one marker through INT 21h AH=02h:
;
;   1. Default handler: INT 24h with AH=0x06 (data-area write) and
;      AL=0 (drive A:). The kernel default handler must return
;      AL=2 (ABORT) and preserve AH=0x06. Mark 'A' if AL==2 and
;      AH==0x06, '!' otherwise.
;
;   2. Custom handler: install a far handler for INT 24h through
;      INT 21h AH=25h AL=24h, then INT 24h with AH=0x02 (FAT read)
;      and AL=0. The custom handler records the incoming AH/AL
;      into [seen_ah]/[seen_al] and returns AL=1 (FAIL). The
;      fixture verifies AH==0x02, AL==0 (the handler saw the
;      drive/class pair) and that INT 24h returned AL=1. Mark
;      'F' on success, '!' otherwise.
;
;   3. Retry: the custom handler returns AL=0 (RETRY) for the
;      next INT 24h, then AL=2 (ABORT) for the one after. The
;      fixture issues INT 24h twice with AH=0x02, AL=0 and
;      checks the first returns 0 and the second returns 2,
;      proving a handler's actual return value is honoured
;      rather than forced to the default. Mark 'R' on success,
;      '!' otherwise.
;
;   4. Terminate with INT 21h AH=00h; the shell must re-prompt.
;
; Observable result on the VGA text screen: "AFR" glued to the
; next prompt, then a fresh "A> " that DIR can be typed at.

        org     0x100

start:
        ; --- 1. Default handler: AH=0x06, AL=0 -> AL=2, AH preserved ---
        mov     ah, 0x06
        xor     al, al
        int     0x24
        cmp     al, 2
        jne     .fail
        cmp     ah, 0x06
        jne     .fail
        mov     ah, 0x02
        mov     dl, 'A'
        int     0x21

        ; --- 2. Install custom handler, INT 24h -> AL=1 (FAIL) ---
        mov     ax, cs
        mov     ds, ax
        mov     dx, custom_handler
        mov     ax, 0x2524
        int     0x21
        mov     byte [mode], 1
        mov     ah, 0x02
        xor     al, al
        int     0x24
        cmp     al, 1
        jne     .fail
        cmp     byte [seen_ah], 0x02
        jne     .fail2
        cmp     byte [seen_al], 0
        jne     .fail2
        mov     ah, 0x02
        mov     dl, 'F'
        int     0x21

        ; --- 3. Retry then abort: first INT 24h returns 0, second 2 ---
        mov     byte [mode], 2
        mov     ah, 0x02
        xor     al, al
        int     0x24
        cmp     al, 0
        jne     .fail
        mov     ah, 0x02
        xor     al, al
        int     0x24
        cmp     al, 2
        jne     .fail
        mov     ah, 0x02
        mov     dl, 'R'
        int     0x21

        mov     ah, 0x00
        int     0x21
.fail:
        mov     ah, 0x02
        mov     dl, '!'
        int     0x21
        mov     ah, 0x00
        int     0x21
        jmp     $
.fail2:
        mov     ah, 0x02
        mov     dl, '?'
        int     0x21
        mov     ah, 0x00
        int     0x21
        jmp     $

; INT 24h handler: records the incoming AH (error class) and AL
; (drive) it was called with, then returns AL per [mode]:
;   mode 1: AL=1 (FAIL)
;   mode 2: first call AL=0 (RETRY), second call AL=2 (ABORT)
; AH is left untouched so the caller can check the class was
; preserved; only AL is set, exactly as a DOS INT 24h handler
; must do.
custom_handler:
        mov     [seen_ah], ah
        mov     [seen_al], al
        cmp     byte [mode], 2
        jne     .fail_mode
        cmp     byte [calls], 0
        jne     .abort_mode
        inc     byte [calls]
        xor     al, al
        iret
.abort_mode:
        mov     al, 2
        iret
.fail_mode:
        mov     al, 1
        iret

mode:   db 0
calls:  db 0
seen_ah: db 0
seen_al: db 0
