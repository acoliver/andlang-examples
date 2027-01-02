; Fixtures for test-largest-program.sh. bigprog.pl appends the rest of the
; image: every word of 16-byte paragraph N holds N.
;   -DPROBE  prints the program segment and the end of memory, both in hex
;   -DEXE    builds the start of an EXE image, otherwise a COM
;   -DPARAS  paragraphs to check, counted from the start of the image
;   -DWAIT   waits for a key before exiting
; The program checks its image, overwrites all memory above it, including the
; transient part of COMMAND, and exits.
        bits 16
%ifdef EXE
        org 0
%else
        org 100h
%endif
CODE    equ 1024

start:
%ifdef PROBE
        mov bx, cs
        call hex
        mov bx, [2]
        call hex
%ifdef CEILING
        int 12h
        mov bx, ax
        call hex
%endif
        int 20h
hex:
        mov cx, 4
.digit:
        push cx
        mov cl, 4
        rol bx, cl
        mov dl, bl
        and dl, 0fh
        add dl, '0'
        cmp dl, '9'
        jbe .show
        add dl, 7
.show:
        mov ah, 2
        int 21h
        pop cx
        loop .digit
        mov dl, ' '
        mov ah, 2
        int 21h
        ret
%else
        mov bp, [2]                     ; end of memory
        push ds                         ; PSP, for the EXE exit
        mov bx, cs
%ifndef EXE
        add bx, 10h
%endif
        mov dx, CODE / 16
        cld
.check:
        mov ax, bx
        add ax, dx
        mov es, ax
        xor di, di
        mov ax, dx
        mov cx, 8
        repe scasw
        jne .bad
        inc dx
        cmp dx, PARAS
        jb .check
%ifdef EXE
        add bx, PARAS
%else
        mov bx, cs
        add bx, 1000h
%endif
.fill:
        cmp bx, bp
        jae .filled
        mov es, bx
        xor di, di
        mov ax, 0cccch
        mov cx, 8
        rep stosw
        inc bx
        jmp .fill
.filled:
        mov dx, good
        jmp short .print
.bad:
        mov dx, wrong
.print:
        push cs
        pop ds
        mov ah, 9
        int 21h
%ifdef WAIT
        xor ah, ah
        int 16h
%endif
%ifdef EXE
        xor ax, ax
        push ax
        retf
%else
        int 20h
%endif
%ifdef EXE
good    db 'EXE FILLED', 13, 10, '$'
wrong   db 'EXE DAMAGED', 13, 10, '$'
%elifdef WAIT
good    db 'SWAP DISK', 13, 10, '$'
wrong   db 'COM DAMAGED', 13, 10, '$'
%else
good    db 'COM FILLED', 13, 10, '$'
wrong   db 'COM DAMAGED', 13, 10, '$'
%endif
        times CODE - ($ - $$) db 0
%endif
