; MZ loader relocates DGROUP. Keep the kernel stack above the complete BSS.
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
        mov sp, 0C000h
        cld
        mov di, offset DGROUP:bss_begin
        mov cx, sp
        sub cx, di
        xor ax, ax
        rep stosb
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
        mov word ptr es:[25h*4], offset int25_entry
        mov word ptr es:[25h*4+2], cs
        mov word ptr es:[26h*4], offset int26_entry
        mov word ptr es:[26h*4+2], cs
        push ds
        pop es
        sti
        call main_
halt_loop:
        hlt
        jmp halt_loop
call5_entry:
        ; Replace the PSP far return with the caller's IP and PSP segment.
        pop ax
        pop ax
        push bp
        mov bp, sp
        xchg ax, [bp+2]
        pop bp
        push ax
        cmp cl, 36
        ja unsupported
        mov ah, cl
        int 21h
        retf
unsupported:
        xor al, al
        retf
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
_TEXT   ends
_DATA   segment word public 'DATA'
        public __acrtused
__acrtused db 0
_DATA   ends
_BSS    segment word public 'BSS'
bss_begin label byte
_BSS    ends
DGROUP  group _DATA, _BSS
        end start
