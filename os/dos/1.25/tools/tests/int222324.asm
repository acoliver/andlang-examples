; Test fixture: exercises the exit-vector handlers (INT 22h/23h/24h) and
; INT 21h AH=0 terminate. COM program, loads at PSP:100h with DS=ES=PSP.
;
; Sequence (each step prints one marker through INT 21h AH=02h, then the
; shell is re-entered through the abort path when the sequence ends):
;   1. Set terminate address: DS:DX = 0:0, then INT 22h. The handler
;      records the address and returns. Mark '2' (ASCII 0x32).
;   2. INT 23h (Ctrl-C exit). The default handler simply returns, so
;      execution continues. Mark '3'.
;   3. INT 24h with AX=0200h (critical error, ABORT). The default handler
;      returns AX=2; the fixture checks AL==2 and marks '4' if so,
;      '!' if not.
;   4. INT 21h AH=00h (terminate). abort_to_shell must restore the shell
;      stack and re-enter the shell prompt. This never returns.
;
; Observable result on the VGA text screen: "234" on the prompt line,
; then a fresh "A> " prompt that DIR can be typed at.

        org     0x100

start:
        ; 1. INT 22h: terminate address DS:DX = 0:0.
        xor     dx, dx
        int     0x22
        mov     ah, 0x02
        mov     dl, '2'
        int     0x21

        ; 2. INT 23h: default handler returns to the program.
        int     0x23
        mov     ah, 0x02
        mov     dl, '3'
        int     0x21

        ; 3. INT 24h: AX=0200h. Default handler returns AX=2 (ABORT).
        mov     ax, 0x0200
        int     0x24
        cmp     al, 2
        jne     .bad24
        mov     ah, 0x02
        mov     dl, '4'
        int     0x21
        jmp     .terminate
.bad24:
        mov     ah, 0x02
        mov     dl, '!'
        int     0x21

.terminate:
        ; 4. INT 21h AH=00h: terminate; shell must regain control.
        mov     ah, 0x00
        int     0x21

        ; Never reached: if the terminate dispatch fails, spin so the
        ; harness observes the missing prompt instead of a hang.
.hang:  jmp     .hang
