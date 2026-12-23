; Test fixture: CHECK.COM proves the resident TSR survives a
; later program. COM program, loads at PSP:100h with DS=ES=CS=PSP.
;
; Sequence:
;   1. If loaded over the TSR's kept block, this code would write
;      its own bytes at PSP:200h. Instead it prints 'C' and
;      terminates, leaving the resident magic untouched.
;   2. The harness compares the linear address of the 'TSRK'
;      magic in pmemsave dumps taken after TSR and after CHECK:
;      the address must be identical and the magic intact.
;
; Observable result: 'C' on the prompt line, then a fresh "A> "
; prompt.

        org     0x100

start:
        mov     ah, 0x02
        mov     dl, 'C'
        int     0x21
        int     0x20
        ; Never reached.
.hang:  jmp     .hang
