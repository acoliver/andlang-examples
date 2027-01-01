; TYPIST.COM: a resident INT 16h hook that types more text than a program
; segment holds. It passes the keyboard through until one of these keys:
;   Ctrl-T  700 lines, then a Ctrl-Z line (71,400 bytes with CR LF)
;   Ctrl-X  642 lines and a short one, then a Ctrl-Z line (65,535 bytes)
;   Ctrl-E  700 lines, then Ctrl-C
;   Ctrl-F  a line with Ctrl-Z inside it, 700 lines, then a Ctrl-Z line
; Each line is a five-digit number and 95 letters.
        cpu 8086
        org 100h
        jmp install

old:    dd 0
state:  db 0                    ; 0 idle, 1 before, 2 lines, 3 after
next:   dw 0                    ; next byte of the text before or after
lines:  dw 0
after:  dw 0
number: dw 0
column: dw 0

; key, line count, text before, text after
keys:   db 'T'-64
        dw 700, none, finish
        db 'X'-64
        dw 642, none, short_line
        db 'E'-64
        dw 700, none, break
        db 'F'-64
        dw 700, inside, finish
        db 0
none:   db 0
inside: db 'ab', 26, 'cd', 13, 0
short_line:
        times 49 db 's'
        db 13
finish: db 26, 13, 0
break:  db 3, 0

hook:   or ah, ah
        jz .read
        jmp far [cs:old]
.read:  push bx
        push cx
        push dx
        push si
        push ds
        push cs
        pop ds
        cld
        cmp byte [state], 0
        jne .type
        pushf
        call far [old]
        mov si, keys
.find:  cmp byte [si], 0
        je .out
        cmp al, [si]
        je .start
        add si, 7
        jmp .find
.start: mov ax, [si+1]
        mov [lines], ax
        mov ax, [si+3]
        mov [next], ax
        mov ax, [si+5]
        mov [after], ax
        mov word [number], 0
        mov word [column], 0
        mov byte [state], 1
.type:  cmp byte [state], 2
        je .line
        mov si, [next]
        lodsb
        mov [next], si
        or al, al
        jz .step
        cmp byte [si], 0
        jne .got
        cmp byte [state], 3
        jne .got
        mov byte [state], 0     ; that was the last key
.got:   mov ah, 1
.out:   pop ds
        pop si
        pop dx
        pop cx
        pop bx
        iret
.step:  mov byte [state], 2
.line:  mov ax, [number]
        cmp ax, [lines]
        jb .text
        mov ax, [after]
        mov [next], ax
        mov byte [state], 3
        jmp .type
.text:  mov bx, [column]
        inc word [column]
        cmp bx, 100
        jne .char
        mov word [column], 0
        inc word [number]
        mov al, 13
        jmp .got
.char:  cmp bx, 5
        jb .digit
        add ax, bx
        xor dx, dx
        mov cx, 26
        div cx
        mov al, dl
        add al, 'a'
        jmp .got
.digit: mov cx, 5
        sub cx, bx              ; the digit to keep is the CXth from the right
        mov bx, 10
.next:  xor dx, dx
        div bx
        loop .next
        mov al, dl
        add al, '0'
        jmp .got

install:
        xor ax, ax              ; DOS 1.25 has no call that reads a vector
        mov es, ax
        cli
        mov ax, [es:16h*4]
        mov [old], ax
        mov ax, [es:16h*4+2]
        mov [old+2], ax
        mov word [es:16h*4], hook
        mov [es:16h*4+2], cs
        sti
        mov dx, install
        int 27h
