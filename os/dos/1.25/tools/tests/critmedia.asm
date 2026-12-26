; QEMU read-only floppy. Two retries must fault again at the same sector.
; Ignore should complete with CF clear. Abort must not return to this child.
bits 16
org 100h
    mov dx, handler
    mov ax, 2524h
    int 21h
    call write_sector
    jc failed
    cmp byte [calls], 3
    jne failed
    cmp byte [wrong], 0
    jne failed
    mov dx, message
    mov ah, 9
    int 21h
    call write_sector
failed:
    mov dl, '!'
    mov ah, 2
    int 21h
    int 20h
write_sector:
    xor ax, ax
    mov bx, 400h
    mov cx, 1
    mov dx, 2000
    int 26h
    pop dx                 ; discard saved FLAGS without changing CF
    ret
handler:
    cmp ax, 0700h          ; drive A, data write
    jne bad
    cmp dx, 2000
    jne bad
    cmp di, 3              ; BIOS write protected
    je checked
bad:
    mov byte [cs:wrong], 1
checked:
    inc byte [cs:calls]
    mov al, 1
    cmp byte [cs:calls], 3
    jb done
    mov al, 0
    je done
    mov al, 2
done:
    iret
calls db 0
wrong db 0
message db 'RRI OK$'
