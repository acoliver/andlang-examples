; Print how many bytes of the caller's stack each DOS call overwrites. Runs
; unchanged on the kernel built from MSDOS.ASM and on the AndLang kernel.
; Results go to the QEMU debug console.
        cpu 8086
        org 100h
ROOM    equ 200
%macro measure 3                        ; label, function, 0 = INT 21h or 1 = CALL 5
        mov si, %%name
        call print
        call fill
        mov dx, fcb
%if %3
        mov cl, %2
        call 5
%else
        mov ah, %2
        int 21h
%endif
        call report
        jmp short %%next
%%name: db 10, 'STACK ', %1, ' ', 0
%%next:
%endmacro

        cld
        ; The call at PSP:5 relies on addresses wrapping at 1 MiB. MSDOS.ASM sets
        ; only the jump at C0h, so copy it to where the call lands with A20 on.
        xor ax, ax
        mov ds, ax
        dec ax
        mov es, ax
        mov si, 0C0h
        mov di, 0D0h
        mov cx, 5
        rep movsb
        push cs
        pop ds
        push cs
        pop es
        mov si, begin
        call print
        measure 'int21-status', 0Bh, 0
        measure 'int21-drive', 19h, 0
        measure 'int21-date', 2Ah, 0
        measure 'int21-open', 0Fh, 0
        measure 'call5-status', 0Bh, 1
        measure 'call5-drive', 19h, 1
        measure 'call5-open', 0Fh, 1
        mov si, finish
        call print
        mov dx, 0F4h
        xor al, al
        out dx, al
        int 20h

; Fill the free stack. Only the diskette interrupt stays enabled, because it
; arrives while DOS is on its own stack.
fill:   pop bp
        in al, 21h
        mov [mask], al
        mov al, 0BBh
        out 21h, al
        mov di, sp
        sub di, ROOM
        mov cx, ROOM
        mov al, 0A5h
        rep stosb
        jmp bp
report: pop bp
        mov di, sp
        sub di, ROOM
        mov cx, ROOM
        mov al, 0A5h
        repe scasb
        je .none
        inc cx
.none:  mov bx, cx                      ; bytes from the lowest change up to SP
        mov al, [mask]
        out 21h, al
        mov al, bl
        call hex
        jmp bp

hex:    mov ah, al
        mov cl, 4
        shr al, cl
        call digit
        mov al, ah
        and al, 15
digit:  add al, 90h
        daa
        adc al, 40h
        daa
        out 0E9h, al
        ret
print:  lodsb
        or al, al
        jz .end
        out 0E9h, al
        jmp short print
.end:   ret

mask:   db 0
begin:  db 10, 'BEGIN', 0
finish: db 10, 'END', 10, 0
fcb:    db 0, 'MISSING TXT'
        times 25 db 0
