; Read CON through an FCB with records that end before, on and after the CR and
; LF of a typed line. Runs unchanged on the kernel built from MSDOS.ASM and on
; the AndLang kernel. tools/ref125/compare-con.sh types the input. Results are
; kept in memory and go to the QEMU debug console at the end, because the
; reference BIOS echoes there.
        cpu 8086
        org 100h
DTA     equ 2000h
LOG     equ 3000h
        cld
        mov si, ready
        call print
        mov si, cases
next:   lodsb
        or al, al
        jz done
        mov [fn], al
        lodsw
        mov [size], ax
        lodsw
        mov [recs], ax
        lodsb
        mov [cap], al
        mov [casep], si
        mov byte [after], 3
        mov di, fcb + 12
        mov cx, 25
        xor al, al
        rep stosb
        mov al, 'C'
        call putc
        mov dx, fcb
        mov ah, 0Fh
        int 21h
        call hex
        call newline
        mov ax, [size]
        mov [fcb + 14], ax
        mov dx, DTA
        mov ah, 1Ah
        int 21h
read:   mov di, DTA
        mov cx, 512
        mov al, 0EEh
        rep stosb
        mov cx, [recs]
        mov dx, fcb
        mov ah, [fn]
        int 21h
        mov [status], al
        mov [got], cx
        call hex
        mov al, ' '
        call putc
        cmp byte [fn], 27h
        jne .bytes
        mov al, [got]
        call hex
        mov al, ' '
        call putc
.bytes: mov ax, [size]
        mul word [recs]
        inc ax                          ; and one byte past the request
        mov cx, ax
        mov si, DTA
.byte:  lodsb
        call hex
        loop .byte
        mov al, ' '
        call putc
        mov al, [fcb + 32]
        call hex
        mov al, [fcb + 33]
        call hex
        call newline
        cmp byte [status], 0
        je .more
        dec byte [after]                ; look at the reads after the end too
        jz .end
.more:  dec byte [cap]
        jnz read
.end:   mov si, [casep]
        jmp next
done:   mov si, result
        call print
        mov si, LOG
        mov cx, [logp]
        sub cx, si
.out:   lodsb
        out 0E9h, al
        loop .out
        mov si, finish
        call print
        mov dx, 0F4h
        xor al, al
        out dx, al
        int 20h

hex:    push cx
        mov ah, al
        mov cl, 4
        shr al, cl
        call .digit
        mov al, ah
        and al, 15
        call .digit
        pop cx
        ret
.digit: add al, 90h
        daa
        adc al, 40h
        daa
putc:   push di
        mov di, [logp]
        stosb
        mov [logp], di
        pop di
        ret
newline: mov al, 10
        jmp short putc
print:  lodsb
        or al, al
        jz .end
        out 0E9h, al
        jmp short print
.end:   ret

%macro case 4                           ; function, record size, records, most reads
        db %1
        dw %2, %3
        db %4
%endmacro
; Each of these reads AB, an empty line, CDE and a line starting with Ctrl-Z.
cases:
%assign n 1
%rep 13
        case 14h, n, 1, 20
%assign n n + 1
%endrep
        case 14h, 128, 1, 20
        case 27h, 1, 3, 20
        case 27h, 1, 4, 20
        case 27h, 1, 100, 20
        case 27h, 3, 4, 20
        case 27h, 5, 2, 20
        ; Stop after the CR of AB; the next open still gets the LF.
        case 14h, 3, 1, 1
        case 14h, 1, 1, 1
        ; A Ctrl-Z inside a line, then the longest line.
        case 14h, 4, 1, 20
        case 14h, 128, 1, 20
        db 0
ready:  db 10, 'READY', 10, 0
result: db 10, 'RESULT', 10, 0
finish: db 'END', 10, 0
fcb:    db 0, 'CON        '
        times 25 db 0
fn:     db 0
size:   dw 0
recs:   dw 0
cap:    db 0
after:  db 0
status: db 0
got:    dw 0
casep:  dw 0
logp:   dw LOG
