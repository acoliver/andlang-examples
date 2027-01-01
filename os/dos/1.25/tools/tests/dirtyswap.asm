; Swap B: while it has an unwritten sector and FAT, on a drive that cannot say
; whether its disk changed. Runs unchanged on the kernel built from MSDOS.ASM
; and on the AndLang kernel. With RESET defined, a disk reset follows the swap;
; otherwise the next call is an open. Results go to the QEMU debug console.
        cpu 8086
        org 100h
%macro dos 3                            ; label, function, FCB
        mov si, %%name
        call print
        mov dx, %3
        mov ah, %2
        int 21h
        call result
        jmp short %%next
%%name: db 10, %1, ' ', 0
%%next:
%endmacro

        cld
        mov dx, on_critical
        mov ax, 2524h
        int 21h
        mov dx, stuck                   ; the port's private change-line call
        mov ax, 252Bh
        int 21h
        mov dx, record
        mov ah, 1Ah
        int 21h
        mov si, begin
        call print
        dos 'create', 16h, newfcb
        mov word [newfcb+14], 128
        dos 'write', 15h, newfcb
        mov si, ready
        call print
        xor ah, ah                      ; the disk is changed during this wait
        int 16h
%ifdef RESET
        mov ah, 0Dh
        int 21h
%endif
        mov dx, input
        mov ah, 1Ah
        int 21h
        dos 'open', 0Fh, oldfcb
        mov word [oldfcb+14], 128
        dos 'read', 14h, oldfcb
        mov si, input
        mov byte [input+10], 0
        call print
        mov dx, record
        mov ah, 1Ah
        int 21h
        dos 'write-again', 15h, newfcb
        dos 'close', 10h, newfcb
        mov ah, 0Dh
        int 21h
        mov si, finish
        call print
        mov dx, 0F4h
        xor al, al
        out dx, al
        int 20h

result: mov ah, al                      ; print AL in hexadecimal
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

on_critical:
        mov al, '!'
        out 0E9h, al
        mov al, 1                       ; retry, then give up
        dec byte [cs:retries]
        jnz .end
        mov al, 2
.end:   iret
stuck:  mov ax, 1
        iret

retries: db 20
begin:  db 10, 'BEGIN', 0
ready:  db 10, 'READY', 0
finish: db 10, 'END', 10, 0
newfcb: db 2, 'DIRTY   TXT'
        times 25 db 0
oldfcb: db 2, 'SWAP    TXT'
        times 25 db 0
record: times 128 db 'D'
input:  times 128 db 0
