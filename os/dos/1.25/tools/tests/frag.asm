; Two full clusters and 1023 bytes of a third, ending in a 127-byte record.
bits 16
org 100h
    mov ax,cs
    mov bx,ds
    cmp ax,bx
    jne fail
    mov bx,es
    cmp ax,bx
    jne fail
    mov bx,ss
    cmp ax,bx
    jne fail
    cmp word [0],20cdh
    jne fail
    cmp [2],ax
    jbe fail
%ifdef TEST_ARGS
    cld
    mov si,args
    mov di,80h
    mov cx,fcbs-args
    repe cmpsb
    jne fail
    mov di,5ch
    mov cx,12
    repe cmpsb
    jne fail
    mov di,6ch
    mov cx,12
    repe cmpsb
    jne fail
    jmp short checked
args: db fcbs-args-2,' a.txt b.sys',13
fcbs: db 0,'A       TXT',0,'B       SYS'
checked:
%else
    cmp word [80h],0d00h
    jne fail
%endif
    cmp word [cs:middle],0x1234
    jne fail
%ifdef TEST_RDBLK
    mov dx,fcb
    mov ah,0fh
    int 21h
    test al,al
    jnz fail
    mov dx,buffer
    mov ah,1ah
    int 21h
    mov word [fcb+14],1
    mov word [fcb+33],6
    mov dx,fcb
    mov cx,4
    mov ah,27h
    int 21h
    cmp al,1
    jne fail
    cmp cx,2
    jne fail
    cmp word [buffer],20cdh
    jne fail
    cmp word [buffer+2],0aaaah
    jne fail
    cmp word [fcb+33],8
    jne fail
    jmp short passed
fcb:
    db 0,'HELLO   COM'
    times 25 db 0
buffer:
    times 4 db 0aah
passed:
%endif
    jmp tail
fail:
    mov ah,2
    mov dl,'X'
    int 21h
    int 20h
    times 1024-($-$$) db 0
middle: dw 0x1234
%ifdef TEST_ARGS
    times 3055-($-$$) db 0
%else
    times 3057-($-$$) db 0
%endif
tail:
    mov ah,2
    mov dl,'L'
    int 21h
    mov ah,2
    mov dl,'Q'
    int 21h
%ifdef TEST_ARGS
    xor ax,ax
    int 21h
%else
    int 20h
%endif
