; Overwrite all memory above this program's segment, including the transient
; part of COMMAND, then wait for a key so the test can change the disk.
        bits 16
        org 100h
        cld
        mov bp, [2]                     ; end of memory
        mov bx, cs
        add bx, 1000h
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
        mov dx, message
        mov ah, 9
        int 21h
        xor ah, ah
        int 16h
        int 20h
message db 'SWAP DISK', 13, 10, '$'
