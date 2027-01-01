; Disk error probe. B: is a blank 1.44 MB disk. An INT 13h hook fails every
; request that covers one chosen sector of B:. Checks the DOS error codes from
; INT 25h, that Retry resumes at the failed sector of a FAT write, that Ignore
; and undefined replies abandon that copy of the FAT, that a failed verify read
; is reported as a write error, and that a chain link past the end of the disk
; is reported as a bad FAT. The INT 24h handler makes console calls, which
; must not disturb the interrupted disk call.
; Prints ERRORS OK, or FAIL and the letter of the failed check.
        bits 16
        org 100h
SPT     equ 18
FATSIZ  equ 9
BADSEC  equ 4                   ; inside the nine-sector first FAT

%macro check 2
        %1 %%ok
        mov al, %2
        jmp fail
%%ok:
%endmacro

start:
        mov dx, on_critical
        mov ax, 2524h
        int 21h
        push es
        xor ax, ax
        mov es, ax
        mov ax, [es:13h*4]
        mov [old13], ax
        mov ax, [es:13h*4+2]
        mov [old13+2], ax
        cli
        mov word [es:13h*4], on_disk
        mov [es:13h*4+2], cs
        sti
        pop es
        mov dx, dta
        mov ah, 1ah
        int 21h

        ; --- each BIOS status gives the original's code, without INT 24h ---
        mov si, codes
.code:
        mov al, [si]
        or al, al
        jz .coded
        mov [status], al
        mov byte [armed], 1
        push si
        mov al, 1
        mov bx, dta
        mov cx, 1
        mov dx, BADSEC
        int 25h
        pop dx
        pop si
        mov byte [armed], 0
        check jc, 'A'
        cmp al, [si+1]
        check je, 'B'
        cmp ah, [si]
        check je, 'C'
        cmp byte [crit_count], 0
        check je, 'D'
        add si, 2
        jmp .code
.coded:
        mov byte [status], 10h

        ; TYPE stops at 1Ah, so the file data must not contain one.
        push cs
        pop es
        cld
        mov di, dta
        mov cx, 512
        mov al, '.'
        rep stosb

        ; --- Retry: the FAT write resumes at the failed sector ---
        mov byte [action], 1
        mov dx, fcb1
        call create_file
        check je, 'E'
        cmp byte [crit_count], 1
        check je, 'F'
        cmp word [crit_ax], 0301h       ; FAT write on drive B:
        check je, 'G'
        cmp word [crit_dx], BADSEC
        check je, 'H'
        cmp word [crit_di], 4           ; data error
        check je, 'I'
        cmp word [resumed], BADSEC
        check je, 'J'

        ; --- Ignore: the rest of this FAT copy is abandoned ---
        mov byte [crit_count], 0
        mov byte [action], 0
        mov dx, fcb2
        call create_file
        check je, 'K'
        cmp byte [crit_count], 1
        check je, 'L'
        cmp word [resumed], 1+FATSIZ
        check je, 'M'

        ; --- an undefined reply acts as Ignore ---
        mov byte [crit_count], 0
        mov byte [action], 3
        mov dx, fcb3
        call create_file
        check je, 'V'
        cmp byte [crit_count], 1
        check je, 'W'
        cmp word [resumed], 1+FATSIZ
        check je, 'X'

        ; --- a failed verify read is a write error; Retry writes again ---
        mov byte [crit_count], 0
        mov byte [action], 1
        mov byte [only], 2
        mov ax, 2e01h
        mov dl, 0
        int 21h
        mov dx, fcb4
        call create_file
        pushf
        mov ax, 2e00h
        mov dl, 0
        int 21h
        popf
        mov byte [only], 0
        check je, 'Y'
        cmp byte [crit_count], 1
        check je, 'Z'
        cmp word [crit_ax], 0301h
        check je, '1'
        cmp word [crit_dx], BADSEC
        check je, '2'
        cmp word [crit_di], 4
        check je, '3'
        cmp word [resumed], BADSEC
        check je, '4'
        cmp byte [resumed_ah], 3
        check je, '5'

        ; --- link the first file's cluster 2 to F00h, past the last cluster ---
        mov byte [crit_count], 0
        mov byte [action], 0
        mov al, 1
        mov bx, dta
        mov cx, 1
        mov dx, 1
        int 25h
        pop dx
        check jnc, 'N'
        mov byte [dta+3], 0
        or byte [dta+4], 0fh
        mov al, 1
        mov bx, dta
        mov cx, 1
        mov dx, 1
        int 26h
        pop dx
        check jnc, 'O'
        mov di, fcb1+12
        mov cx, 25
        xor al, al
        rep stosb
        mov dx, fcb1
        mov ah, 0fh
        int 21h
        or al, al
        check jz, 'P'
        mov word [fcb1+14], 512
        mov dx, fcb1
        mov ah, 14h
        int 21h
        or al, al
        check jz, 'Q'
        cmp byte [crit_count], 0
        check je, 'R'
        mov dx, fcb1
        mov ah, 14h
        int 21h
        ; The bad link is reported, then the read of its sector fails and is
        ; ignored, so the record counts as read.
        or al, al
        check jz, 'S'
        cmp byte [crit_count], 2
        check je, 'T'
        cmp word [first_ax], 8001h
        check je, 'U'
        cmp word [crit_ax], 0601h
        check je, '6'

        mov dx, passed
        jmp short finish
fail:
        mov [failed+5], al
        mov dx, failed
finish:
        push dx
        mov byte [armed], 0
        xor ax, ax
        mov es, ax
        cli
        mov ax, [old13]
        mov [es:13h*4], ax
        mov ax, [old13+2]
        mov [es:13h*4+2], ax
        sti
        pop dx
        mov ah, 9
        int 21h
        int 20h

; DX = FCB. Write two 512-byte records, then close with the fault armed.
; ZF set on success.
create_file:
        mov bp, dx
        mov ah, 16h
        int 21h
        or al, al
        jnz .done
        mov word [bp+14], 512
        mov cx, 2
.write:
        push cx
        mov dx, bp
        mov ah, 15h
        int 21h
        pop cx
        or al, al
        jnz .done
        loop .write
        mov byte [armed], 1
        mov dx, bp
        mov ah, 10h
        int 21h
        mov byte [armed], 0
        or al, al
.done:
        ret

on_disk:
        cmp dl, 1
        jne .chain
        cmp ah, 2
        jb .chain
        cmp ah, 3
        ja .chain
        push ax
        push bx
        push dx
        mov bx, ax                      ; BL = sector count, BH = function
        mov al, ch
        mov ah, 2
        mul ah
        add al, dh
        mov dl, SPT
        mul dl
        mov dl, cl
        and dx, 3fh
        add ax, dx
        dec ax                          ; AX = first sector
        cmp byte [cs:watch], 0
        je .range
        mov byte [cs:watch], 0
        mov [cs:resumed], ax
        mov [cs:resumed_ah], bh
.range:
        cmp byte [cs:armed], 0
        je .pass
        cmp byte [cs:only], 0
        je .either
        cmp bh, [cs:only]
        jne .pass
.either:
        cmp ax, BADSEC
        ja .pass
        xor bh, bh
        add ax, bx
        cmp ax, BADSEC
        jbe .pass
        pop dx
        pop bx
        pop ax
        mov ah, [cs:status]
        mov al, 0
        stc
        sti
        retf 2
.pass:
        pop dx
        pop bx
        pop ax
.chain:
        jmp far [cs:old13]

on_critical:
        cmp byte [cs:crit_count], 0
        jne .later
        mov [cs:first_ax], ax
.later:
        mov [cs:crit_ax], ax
        mov [cs:crit_dx], dx
        mov [cs:crit_di], di
        inc byte [cs:crit_count]
        mov byte [cs:armed], 0
        mov byte [cs:watch], 1
        push ds
        push dx
        push cs
        pop ds
        mov dx, nothing
        mov ah, 9
        int 21h
        mov ah, 0bh
        int 21h
        pop dx
        pop ds
        mov al, [cs:action]
        iret

nothing     db '$'

codes       db 03h, 0, 80h, 2, 10h, 4, 40h, 6, 04h, 8, 0cch, 10, 20h, 12, 0
fcb1        db 2, 'ONE     BIN'
            times 25 db 0
fcb2        db 2, 'TWO     BIN'
            times 25 db 0
fcb3        db 2, 'THREE   BIN'
            times 25 db 0
fcb4        db 2, 'FOUR    BIN'
            times 25 db 0
old13       dd 0
only        db 0                ; INT 13h function to fail, 0 for both
resumed_ah  db 0
status      db 0
armed       db 0
watch       db 0
action      db 0
crit_count  db 0
crit_ax     dw 0
first_ax    dw 0                ; AX of the first call
crit_dx     dw 0
crit_di     dw 0
resumed     dw 0
passed      db 'ERRORS OK', 13, 10, '$'
failed      db 'FAIL ?', 13, 10, '$'
dta:
