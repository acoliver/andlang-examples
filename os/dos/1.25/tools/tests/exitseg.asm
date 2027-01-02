; Terminate with CS in a segment other than the PSP. Each segment holds its
; own exit addresses at offset 10, and the letter sent to port E9h shows which
; were used: C for the segment in CS, P for the PSP.
; CASE: 0 = INT 20h, 1 = INT 21h AH=0, 2 = INT 27h.
bits 16
org 100h
        mov word [10], from_psp
        mov [12], cs
        mov ax, cs
        mov [other+12], ax
        mov [other+16], ax
        mov [other+20], ax
        mov bx, other
        mov cl, 4
        shr bx, cl
        add ax, bx
        push ax
        mov ax, go-other
        push ax
        mov dx, 1000h
        mov ah, 0
        retf
from_psp:
        mov al, 'P'
        jmp report
from_cs:
        mov al, 'C'
report: out 0xe9, al
        mov al, 10
        out 0xe9, al
        mov al, 0
        out 0xf4, al
        jmp $
        align 16
other:  times 10 db 0
        dw from_cs, 0, from_cs, 0, from_cs, 0
go:
%if CASE == 0
        int 20h
%elif CASE == 1
        int 21h
%else
        int 27h
%endif
        jmp $
