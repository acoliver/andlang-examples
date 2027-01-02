; Test boot sector. Fail any INT 13h transfer that runs past the track end, as
; a PC BIOS does, then start the real boot sector saved in the last sector.
        cpu 8086
        org 0
        db 0EBh, 3Ch, 90h
        times 59 db 0                   ; the image's BPB
start:  cli
        xor ax, ax
        mov ss, ax
        mov sp, 7C00h
        mov ds, ax
        ; Keep the INT 13h hook between the BIOS data and the kernel.
        mov ax, 50h
        mov es, ax
        mov si, 7C00h
        xor di, di
        mov cx, 128
        cld
        rep movsw
        jmp 50h:moved
moved:  mov ax, [13h*4]
        mov [cs:old13], ax
        mov ax, [13h*4+2]
        mov [cs:old13+2], ax
        mov word [13h*4], disk
        mov [13h*4+2], cs
        sti
        xor ax, ax
        mov es, ax
        mov ax, 0201h
        mov bx, 7C00h
        mov cx, 4F12h                   ; cylinder 79, head 1, sector 18
        mov dx, 0100h
        int 13h
        jc $
        jmp 0:7C00h
disk:   cmp ah, 2
        jb .pass
        cmp ah, 3
        ja .pass
        push cx
        and cl, 3Fh
        add cl, al
        cmp cl, 19
        pop cx
        ja .past
.pass:  jmp far [cs:old13]
.past:  mov ax, 0401h
        sti
        stc
        retf 2
old13:  dd 0
        times 256-($-$$) db 0
        times 254 db 0
        dw 0AA55h
