; The header is two paragraphs, so the image starts at the next 512-byte page.
; The gap is filled with INT 3, and the last page of the file is short.
bits 16
org 0
        db 'MZ'
        dw endfile % 512, (endfile + 511) / 512
        dw 1, 2, 16, 0xffff
        dw 0x20, 0x100, 0, start-image, 0, 28, 0
        dw target-image, 0
        times 512-($-$$) db 0xcc
image:
target: dw 0x1234
start:
        mov ax, ds
        mov bx, es
        cmp ax, bx
        jne fail
        cmp word [0], 0x20cd
        jne fail
        add ax, 16
        mov bx, cs
        cmp ax, bx
        jne fail
        add ax, 0x20
        mov dx, ss
        cmp ax, dx
        jne fail
        cmp sp, 0x100
        jne fail
        add bx, 0x1234
        cmp [cs:target-image], bx
        jne fail
        mov ah, 2
        mov dl, 'E'
        int 21h
        mov ah, 2
        mov dl, 'X'
        int 21h
        mov dl, 'R'
        jmp done
fail:   mov dl, 'F'
done:   mov ah, 2
        int 21h
        ; INT 20h needs CS at the PSP, so return to the one at PSP:0.
        push ds
        xor ax, ax
        push ax
        retf
        times 488-($-image) db 0
endfile equ $-$$
