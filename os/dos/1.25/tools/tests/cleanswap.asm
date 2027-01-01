; Read B:SWAP.TXT, wait for the disk to be replaced, then open and read it
; again. Nothing is waiting to be written. With STUCK defined, the kernel's
; private INT 2Bh always reports a change, as on a drive with no change line.
        cpu 8086
        org 100h
%ifdef STUCK
        xor ax, ax
        mov es, ax
        mov ax, [es:2Bh*4]
        mov [old2b], ax
        mov ax, [es:2Bh*4+2]
        mov [old2b+2], ax
        cli
        mov word [es:2Bh*4], stuck
        mov [es:2Bh*4+2], cs
        sti
%endif
        mov dx, record
        mov ah, 1Ah
        int 21h
        call show
        mov dx, ready
        mov ah, 9
        int 21h
        mov ah, 8                       ; the disk is changed during this wait
        int 21h
        call show
        mov dx, done
        mov ah, 9
        int 21h
%ifdef STUCK
        xor ax, ax
        mov es, ax
        cli
        mov ax, [old2b]
        mov [es:2Bh*4], ax
        mov ax, [old2b+2]
        mov [es:2Bh*4+2], ax
        sti
%endif
        int 20h

show:   push cs
        pop es
        cld
        mov di, fcb+12
        mov cx, 25
        xor al, al
        rep stosb
        mov dx, fcb
        mov ah, 0Fh
        int 21h
        or al, al
        jnz .fail
        mov dx, fcb
        mov ah, 14h
        int 21h
        cmp al, 3                       ; a zero-filled partial record
        jne .fail
        mov byte [record+12], '$'
        mov dx, record
        jmp short .print
.fail:  mov dx, failed
.print: mov ah, 9
        int 21h
        ret
%ifdef STUCK
stuck:  mov ax, 1
        iret
old2b:  dd 0
%endif
ready:  db 'READY TO SWAP', 13, 10, '$'
done:   db 'SWAP DONE', 13, 10, '$'
failed: db 'SWAP TEST FAILED', 13, 10, '$'
fcb:    db 2, 'SWAP    TXT'
        times 25 db 0
record: times 128 db 0
