; Stay resident and change one byte of each sector written to A: that starts
; with VERIFYME, while INT 13h reports success. Writing the same sector again
; straight afterwards stores the right data.
        cpu 8086
        org 100h
        jmp install
old13:  dd 0
last:   dw 0FFFFh, 0FFFFh               ; CX and DX of the last bad write
disk:   cmp ax, 0301h
        jne .pass
        or dl, dl
        jnz .pass
        push cx
        push si
        push di
        push ds
        push cs
        pop ds
        mov si, magic
        mov di, bx
        mov cx, 4
        cld
        repe cmpsw
        pop ds
        pop di
        pop si
        pop cx
        jne .pass
        cmp cx, [cs:last]
        jne .spoil
        cmp dx, [cs:last+2]
        jne .spoil
        mov word [cs:last], 0FFFFh
.pass:  jmp far [cs:old13]
.spoil: mov [cs:last], cx
        mov [cs:last+2], dx
        xor byte [es:bx+100], 1
        pushf
        call far [cs:old13]
        pushf
        xor byte [es:bx+100], 1
        popf
        sti
        retf 2
magic:  db 'VERIFYME'
install:
        xor ax, ax
        mov es, ax
        mov ax, [es:13h*4]
        mov [old13], ax
        mov ax, [es:13h*4+2]
        mov [old13+2], ax
        cli
        mov word [es:13h*4], disk
        mov [es:13h*4+2], cs
        sti
        mov dx, install
        int 27h
