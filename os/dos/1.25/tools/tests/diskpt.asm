; DOS 1.25 GETFATPT, GETFATPTDL and GETDSKPT on the mkboot floppy.
        bits 16
        org 100h
        mov si, 1234h
        mov di, 5678h
        mov ah, 1bh
        int 21h
        mov [cs:fat], bx
        mov [cs:segment_fat], ds
        call check_fat
        mov ah, 1ch
        xor dx, dx
        int 21h
        call check_fat
        mov ah, 1ch
        mov dx, 1
        int 21h
        call check_fat

        mov ax, 1cffh
        mov bx, 1111h
        mov cx, 2222h
        mov dx, 33ffh
        int 21h
        cmp al, 0ffh
        jne fail
        cmp bx, 1111h
        jne fail
        cmp cx, 2222h
        jne fail
        cmp dx, 33ffh
        jne fail
        mov ax, ds
        mov bp, cs
        cmp ax, bp
        jne fail

        mov ah, 1fh
        int 21h
        mov ax, ds
        cmp ax, [cs:segment_fat]
        jne fail
        cmp cx, 2222h
        jne fail
        cmp dx, 33ffh
        jne fail
        mov ax, [bx+18]
        cmp ax, [cs:fat]
        jne fail
        mov si, bx
        mov di, geometry
        mov cx, 18
        cld
        repe cmpsb
        jne fail
        push cs
        pop ds
        mov ah, 19h
        int 21h
        test al, al
        jnz fail
        mov dx, success
        mov ah, 9
        int 21h
        int 20h

check_fat:
        cmp al, 2
        jne fail
        cmp cx, 512
        jne fail
        cmp dx, 1423
        jne fail
        cmp si, 1234h
        jne fail
        cmp di, 5678h
        jne fail
        mov ax, ds
        cmp ax, [cs:segment_fat]
        jne fail
        cmp bx, [cs:fat]
        jne fail
        cmp word [bx], 0fff0h       ; mkboot floppy descriptor F0h, not hard disk F8h
        jne fail
        cmp byte [bx+2], 0ffh
        jne fail
        cmp word [bx+3], 4003h
        jne fail
        push cs
        pop ds
        ret
fail:
        mov dl, 'X'
        mov ah, 2
        int 21h
        int 20h
fat dw 0
segment_fat dw 0
geometry db 0,0
        dw 512
        db 1,1
        dw 1
        db 2
        dw 224,33,1424
        db 9
        dw 19
success db 'FAT+DPB OK$'
