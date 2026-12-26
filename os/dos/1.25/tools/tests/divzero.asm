; Test fixture: actual divide by zero. The kernel routes INT 00h to the
; INT 20h terminate handler, so the divide fault must abort to the shell
; rather than IRET back into the faulting DIV.
;
; The fixture prints 'D' through INT 21h AH=02h, then executes DIV by a
; zero divisor. The shell must regain control with a fresh "A> " prompt.

        org     0x100

start:
        mov     ah, 0x02
        mov     dl, 'D'
        int     0x21

        mov     ax, 1
        xor     bx, bx        ; divisor 0 -> INT 00h
        div     bx

        ; Never reached if the divide fault aborts correctly.
.hang:  jmp     .hang
