; MZ loader relocates DGROUP. Keep the kernel stack above the complete BSS and
; below the per-drive FATs and COMMAND, which main loads while on this stack.
        .8086
_TEXT   segment byte public 'CODE'
        assume cs:_TEXT, ds:DGROUP
        extrn main_:near
        public start, _cstart_
        public int25_entry, int26_entry
_cstart_:
start:
        cli
        mov ax, seg DGROUP
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 4800h
        cld
        mov di, offset DGROUP:bss_begin
        ; Clear the per-drive FATs above the stack too.
        mov cx, 0C000h
        sub cx, di
        xor ax, ax
        rep stosb
        ; Mark the stack before the first push for the guest watermark test.
        mov di, 2800h
        mov cx, 1000h
        mov ax, 0a55ah
        rep stosw
        xor ax, ax
        ; PSP:5 far call targets physical C0h on the 8086.
        mov es, ax
        mov byte ptr es:[0c0h], 0eah
        mov word ptr es:[0c1h], offset call5_entry
        mov word ptr es:[0c3h], cs
        ; The same segmented PSP target reaches 1000C0h with A20 enabled.
        mov ax, 0ffffh
        mov es, ax
        mov byte ptr es:[0d0h], 0eah
        mov word ptr es:[0d1h], offset call5_entry
        mov word ptr es:[0d3h], cs
        xor ax, ax
        mov es, ax
        mov word ptr es:[21h*4], offset int21_entry
        mov word ptr es:[21h*4+2], cs
        mov word ptr es:[2dh*4], offset int21_leave
        mov word ptr es:[2dh*4+2], cs
        mov word ptr es:[25h*4], offset int25_entry
        mov word ptr es:[25h*4+2], cs
        mov word ptr es:[26h*4], offset int26_entry
        mov word ptr es:[26h*4+2], cs
        mov word ptr es:[2bh*4], offset int2b_entry
        mov word ptr es:[2bh*4+2], cs
        push ds
        pop es
        sti
        call main_
halt_loop:
        hlt
        jmp halt_loop
unsupported:
        xor al, al
        iret
call5_entry:
        ; Turn the PSP far return and the caller's IP into an interrupt frame.
        pop ax
        pop ax
        pop word ptr cs:[call5_ip]
        pushf
        cli
        push ax
        push word ptr cs:[call5_ip]
        cmp cl, 36
        ja unsupported
        mov ah, cl
; Use no more of the caller's stack than MSDOS.ASM: nine registers above the
; interrupt frame. The order puts each one where main.and expects it from
; USER_BP, which is SP - 6 here. INT 2Ch is int21_handler, which leaves the
; entry stack at once, so a nested call may reuse it.
int21_entry:
        push ax
        push cx
        push dx
        push bx
        push es
        push bp
        push si
        push di
        push ds
        mov bp, sp
        mov ax, ss
        mov es, ax
        mov ax, seg DGROUP
        mov ss, ax
        mov sp, offset DGROUP:entry_top
        mov ax, es:[bp+16]
        int 2ch
; int21_handler returns here with the caller's SS and SP pushed.
int21_leave:
        cli
        pop bp
        pop ax
        mov ss, ax
        mov sp, bp
        pop ds
        pop di
        pop si
        pop bp
        pop es
        pop bx
        pop dx
        pop cx
        pop ax
        iret
call5_ip dw 0
; The DOS absolute I/O ABI returns with RETF, leaving the original FLAGS
; on the caller stack. Reuse the INT 21h register frame and stack switch.
int25_entry:
        mov ah, 0feh
        jmp short absolute_io
int26_entry:
        mov ah, 0ffh
absolute_io:
        int 21h
        or ax, ax
        jz absolute_done
        stc
absolute_done:
        retf
; Private: return AX=1 when floppy drive DL signals a media change. The line
; is only visible while the drive is selected with its motor on. Restore the
; motor and selection state that the BIOS keeps at 40:3F.
int2b_entry:
        push bx
        push cx
        push dx
        push ds
        mov ax, 40h
        mov ds, ax
        mov bl, ds:[3fh]
        mov bh, bl
        mov cl, 4
        shl bh, cl
        shr bl, cl
        and bl, 3
        or bl, bh
        or bl, 0ch
        mov cl, dl
        and cl, 3
        mov al, 10h
        shl al, cl
        or al, cl
        or al, bh
        or al, 0ch
        mov dx, 3f2h
        out dx, al
        mov dx, 3f7h
        in al, dx
        in al, dx
        mov ah, al
        mov al, bl
        mov dx, 3f2h
        out dx, al
        mov al, ah
        rol al, 1
        and ax, 1
        pop ds
        pop dx
        pop cx
        pop bx
        iret
_TEXT   ends
_DATA   segment word public 'DATA'
        public __acrtused
__acrtused db 0
_DATA   ends
_BSS    segment word public 'BSS'
bss_begin label byte
entry_stack db 256 dup (?)
entry_top label byte
_BSS    ends
DGROUP  group _DATA, _BSS
        end start
