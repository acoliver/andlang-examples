; Test fixture: TSR.COM stays resident through INT 27h.
; COM program, loads at PSP:100h with DS=ES=CS=PSP.
;
; Sequence:
;   1. Write the magic 'TSRK' at PSP:200h (a resident-state marker
;      above the code). The keep size is 0x210 bytes, which covers
;      the PSP header and this code.
;   2. Print 'R' through INT 21h AH=02h.
;   3. DX=0x210, INT 27h. The shell's INT 27h handler advances the
;      launch area past the kept block and the kernel's ABORT path
;      returns control to the prompt loop.
;
; Observable result: 'R' on the prompt line, then a fresh "A> "
; prompt. The kept bytes at PSP:200h must still read 'TSRK' after
; the next program runs, which the harness proves with pmemsave:
; the magic is at the same linear address after CHECK.COM runs
; (CHECK is loaded above the kept block, not over it).

        org     0x100

start:
        ; Magic at PSP:200h, above the code: 54 53 52 4B.
        mov     bx, 0x200
        mov     byte [bx], 'T'
        mov     byte [bx+1], 'S'
        mov     byte [bx+2], 'R'
        mov     byte [bx+3], 'K'
        mov     ah, 0x02
        mov     dl, 'R'
        int     0x21
        mov     dx, 0x210
        int     0x27
        ; INT 27h returns control to the shell; never reached.
.hang:  jmp     .hang
