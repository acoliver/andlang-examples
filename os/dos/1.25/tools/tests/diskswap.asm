; Leave unwritten file data and FAT changes for B:, wait for the disk to be
; replaced, then flush and read SWAP.TXT from the replacement.
        org 100h
        mov dx, newfcb
        mov ah, 16h             ; create
        int 21h
        or al, al
        jnz fail
        mov word [newfcb+14], 128
        mov dx, record
        mov ah, 1Ah             ; set the transfer address
        int 21h
        mov dx, newfcb
        mov ah, 15h             ; sequential write, buffered
        int 21h
        or al, al
        jnz fail
        mov dx, ready
        mov ah, 9
        int 21h
        mov ah, 8               ; the disk is changed during this wait
        int 21h
        mov ah, 0Dh             ; disk reset flushes the buffers
        int 21h
        mov dx, oldfcb
        mov ah, 0Fh             ; open
        int 21h
        or al, al
        jnz fail
        mov word [oldfcb+14], 128
        mov dx, oldfcb
        mov ah, 14h             ; sequential read, a zero-filled partial record
        int 21h
        cmp al, 3
        jne fail
        mov byte [record+12], '$'
        mov dx, record
        jmp short show
fail:   mov dx, failed
show:   mov ah, 9
        int 21h
        int 20h

ready:  db 'READY TO SWAP', 13, 10, '$'
failed: db 'SWAP TEST FAILED', 13, 10, '$'
newfcb: db 2, 'DIRTY   TXT'
        times 25 db 0
oldfcb: db 2, 'SWAP    TXT'
        times 25 db 0
record: times 128 db 'D'
