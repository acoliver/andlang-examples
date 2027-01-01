; Stay resident and fail every INT 13h read of sector BADSEC on drive A:.
        cpu 8086
        org 100h
SPT     equ 18
        jmp install
old13:  dd 0
disk:   cmp ah, 2
        jne .pass
        or dl, dl
        jnz .pass
        push ax
        push bx
        push dx
        mov bl, al                      ; sector count
        xor bh, bh
        mov al, ch
        mov ah, 2
        mul ah
        add al, dh
        mov dl, SPT
        mul dl
        mov dl, cl
        and dx, 3Fh
        add ax, dx
        dec ax                          ; AX = first sector
        cmp ax, BADSEC
        ja .other
        add ax, bx
        cmp ax, BADSEC
        jbe .other
        pop dx
        pop bx
        pop ax
        mov ax, 1000h                   ; data error, nothing read
        sti
        stc
        retf 2
.other: pop dx
        pop bx
        pop ax
.pass:  jmp far [cs:old13]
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
