; Minimal clean-room BIOS interface at 0060:0000 for the generated MSVER
; build. Console output goes to QEMU debugcon (port E9h).
        cpu 8086
        org 0
        jmp near init
        jmp near stat
        jmp near cin
        jmp near cout
        jmp near nop_
        jmp near nop_
        jmp near nop_
        jmp near dread
        jmp near dwrite
        jmp near dskchg
        jmp near nop_
        jmp near nop_
        jmp near gettime
        jmp near nop_
        jmp near mapdev
stat:   xor al,al
        retf
cin:    mov al,13
        retf
cout:   out 0xE9,al
nop_:   retf
dskchg: mov ah,1
        clc
        retf
gettime: xor ax,ax
        xor cx,cx
        xor dx,dx
        retf
mapdev: retf
dread:  mov ah,2
        jmp short disk
dwrite: mov ah,3
disk:   mov [cs:op],ah
        mov si,cx
.next:  push ax
        push bx
        push cx
        push dx
        mov ax,dx
        mov cl,16
        div cl                  ; 8 spt * 2 heads
        mov ch,al
        mov al,ah
        xor ah,ah
        mov cl,8
        div cl
        mov dh,al
        mov cl,ah
        inc cl
        mov dl,0
        push es
        mov ax,ds
        mov es,ax
        mov ah,[cs:op]
        mov al,1
        int 0x13
        pop es
        pop dx
        pop cx
        pop bx
        pop ax
        jc .err
        add bx,512
        inc dx
        loop .next
        clc
        retf
.err:   mov ax,12
        stc
        retf
op:     db 0

init:   cli
        mov ax,cs
        mov ss,ax
        mov sp,stacktop
        sti
        mov ds,ax
        mov si,inittab
        mov dx,0x9000
        call 0x100:0
        ; DS = program segment prepared by SETMEM
        mov ax,ds
        mov es,ax
        mov word [0x0A],quit
        mov word [0x0C],0x60
        push ds
        mov ax,cs
        mov ds,ax
        mov dx,fcb
        mov ah,0x0F
        int 0x21
        test al,al
        jnz bad
        mov word [fcb+14],1
        mov cx,[fcb+16]
        pop ds
        push ds
        mov dx,0x100
        mov ah,0x1A
        int 0x21
        push ds
        mov ax,cs
        mov ds,ax
        mov dx,fcb
        pop ax
        push ax
        mov ah,0x27
        int 0x21
        pop ds
        pop ds
        mov dx,0x80
        mov ah,0x1A
        int 0x21
        mov ax,ds
        cli
        mov ss,ax
        mov sp,0xFFFE
        sti
        mov es,ax
        mov word [0xFFFE],0
        push ax
        mov bx,0x100
        push bx
        retf
bad:    mov al,'?'
        out 0xE9,al
quit:   mov al,10
        out 0xE9,al
        mov al,'$'
        out 0xE9,al
.h:     hlt
        jmp .h
fcb:    db 1,'BNDRY   COM'
        times 25 db 0
inittab: db 10                  ; MSVER IO.ASM has six base plus four CONVERT drivers
        db 0
        dw dpt
        db 0
        dw dpt
        db 1
        dw dpt
        db 1
        dw dpt
        db 2
        dw dpt
        db 2
        dw dpt
        db 3
        dw dpt
        db 3
        dw dpt
        db 4
        dw dpt
        db 4
        dw dpt
dpt:    dw 512
        db 2
        dw 32                   ; reserved: boot, BIOS, kernel
        db 2
        dw 112
        dw 640
        times 256 db 0
stacktop:
