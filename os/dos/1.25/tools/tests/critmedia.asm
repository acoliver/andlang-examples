; QEMU read-only floppy. Two retries must fault again at the same sector.
; Ignore completes the create. INT 26h reports the error without INT 24h.
; Abort must not return to this child.
bits 16
org 100h
    mov dx, handler
    mov ax, 2524h
    int 21h
    call create
    or al, al
    jnz failed
    cmp byte [calls], 3
    jne failed
    xor ax, ax
    mov bx, 400h
    mov cx, 1
    mov dx, 2000
    int 26h
    pop dx                  ; discard saved FLAGS without changing CF
    jnc failed
    cmp ax, 0300h           ; write protect
    jne failed
    cmp byte [calls], 3
    jne failed
    cmp byte [wrong], 0
    jne failed
    mov dx, message
    mov ah, 9
    int 21h
    call create
failed:
    mov dl, '!'
    mov ah, 2
    int 21h
    int 20h
create:
    mov dx, fcb
    mov ah, 16h
    int 21h
    ret
handler:
    cmp ax, 0500h           ; drive A, directory write
    jne bad
    cmp dx, 19
    jb bad
    cmp dx, 33
    jae bad
    or di, di               ; write protect
    jz checked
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
fcb db 0, 'NEWFILE TXT'
    times 25 db 0
