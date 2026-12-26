        cpu 8086
        org 0x7C00
        cli
        xor ax,ax
        mov ss,ax
        mov sp,0x7C00
        sti
        mov ax,0x60
        mov es,ax
        xor bx,bx
        mov si,1
        mov di,5
        call load
        mov ax,0x100
        mov es,ax
        xor bx,bx
        mov si,6
        mov di,26
        call load
        jmp 0x60:0
load:   mov ax,si
        mov cl,16
        div cl
        mov ch,al
        mov al,ah
        xor ah,ah
        mov cl,8
        div cl
        mov dh,al
        mov cl,ah
        inc cl
        mov dl,0
        mov ax,0x0201
        int 0x13
        jc load
        add bx,512
        inc si
        dec di
        jnz load
        ret
        times 510-($-$$) db 0
        dw 0xAA55
