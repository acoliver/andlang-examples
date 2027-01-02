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
%ifdef KEYBOARD
cin:    mov ah,0
        int 0x16
        retf
%else
cin:    mov al,13
        retf
%endif
cout:   out 0xE9,al
nop_:   retf
; Each drive has one I/O driver, so DSKCHG leaves AL alone. AH=0 says the
; disk may have changed: DOS reads the FAT again unless it has unwritten data.
dskchg: mov ah,0
        clc
        retf
gettime: xor ax,ax
        xor cx,cx
        xor dx,dx
        retf
mapdev: retf
dread:  mov byte [cs:verify],0
        mov ah,2
        jmp short disk
dwrite: mov [cs:verify],ah      ; DOS passes its VERIFY flag in AH
        mov ah,3
disk:   mov [cs:op],ah
        mov [cs:unit],al
        mov si,cx
.next:  push ax
        push bx
        push cx
        push dx
        mov ax,dx
        cmp ax,640              ; a bad FAT link can lead past the disk
        jae .range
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
        mov dl,[cs:unit]
        push es
        mov ax,ds
        mov es,ax
        mov ah,[cs:op]
        mov al,1
        int 0x13
        jc .io
        cmp byte [cs:verify],0
        je .io
        push cs                 ; read the sector back
        pop es
        mov bx,vbuf
        mov ax,0x0201
        int 0x13
.io:    pop es
.done:  pop dx
        pop cx
        pop bx
        pop ax
        jc .err
        add bx,512
        inc dx
        loop .next
        clc
        retf
.range: stc
        jmp short .done
.err:   mov ax,12
        stc
        retf
op:     db 0
unit:   db 0
verify: db 0

init:   cli
        mov ax,cs
        mov ss,ax
        mov sp,stacktop
        sti
        mov ds,ax
        mov si,inittab
%ifdef BIOS_MEMORY
        ; Use the same INT 12h conventional-memory limit as the port.
        int 12h
        mov cl,6
        shl ax,cl
        mov dx,ax
%else
        mov dx,0x9000
%endif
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
inittab: db 4
        db 0
        dw dpt
        db 1
        dw dptb
        db 2
        dw dpt
        db 3
        dw dpt
dpt:    dw 512
        db 2
        dw 32                   ; reserved: boot, BIOS, kernel
        db 2
        dw 112
        dw 640
dptb:   dw 512                  ; B: has an ordinary one-sector boot area
        db 2
        dw 1
        db 2
        dw 112
        dw 640
        times 256 db 0
stacktop:
%if ($-$$) > 0x800
%error BIOS runs into the verify buffer
%endif
vbuf    equ 0x800               ; up to the kernel at 0100:0000
