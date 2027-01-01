; FAT mirror recovery probe. A: is the boot disk, B: a blank 1.44 MB disk.
; An INT 13h hook fails reads of B:'s FAT copies with status 10h (CRC), and
; this program's INT 24h handler answers the critical errors. QEMU's floppy
; controller hides backend read errors, so the fault is injected in the guest.
; Prints RECOVER OK, then ends through INT 24h Abort. 'FAIL n' names a check.
        bits 16
        org 100h

SPT     equ 18
HEADS   equ 2
FATSIZ  equ 9

IGNORE  equ 0
RETRY   equ 1
ABORT   equ 2

NONE    equ 0
PRIMARY equ 1
BOTH    equ 2

%macro check 2                  ; condition-fails jump, check number
        %1 %%ok
        mov al, %2
        jmp fail
%%ok:
%endmacro

start:
        mov dx, on_critical
        mov ax, 2524h
        int 21h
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
        push cs
        pop es
        mov dx, dta
        mov ah, 1ah
        int 21h

        ; Seed one file per drive; each spans more than one cluster.
        mov dx, fcb_a
        mov bl, 10h
        call create_file
        check je, '1'
        mov dx, fcb_b
        mov bl, 20h
        call create_file
        check je, '2'

        ; --- unreadable primary, readable mirror: no INT 24h ---
        mov byte [mode], PRIMARY
        mov dx, fcb_b
        call open_file
        check je, '3'
        cmp byte [crit_count], 0
        check je, '4'
        cmp byte [mirror_hits], 0
        check ja, '5'
        mov bl, 20h
        mov dx, fcb_b
        mov cx, 4
        call read_records
        check je, '6'
        ; Allocation must work from the mirror and keep FILEB's chain.
        mov dx, fcb_n
        mov bl, 30h
        call create_file
        check je, '7'
        cmp byte [crit_count], 0
        check je, '8'

        ; --- both copies fail; Retry until the primary reads again ---
        mov byte [mode], NONE
        mov dx, fcb_a
        call open_file
        check je, '9'
        call arm_both
        mov byte [action], RETRY
        mov dx, fcb_b
        call open_file
        check je, 'A'
        cmp byte [crit_count], 3
        check je, 'B'
        cmp word [crit_ax], 0201h       ; FAT read on drive B:
        check je, 'C'
        cmp word [crit_di], 4           ; data error
        check je, 'D'

        ; --- Ignore with A:'s FAT resident: B: carries on with its last one ---
        mov dx, fcb_a
        call open_file
        check je, 'E'
        mov bl, 10h
        mov dx, fcb_a
        mov cx, 1
        call read_records
        check je, 'F'
        call arm_both
        mov byte [action], IGNORE
        mov dx, fcb_b
        call open_file
        check je, 'G'
        cmp byte [crit_count], 1
        check je, 'H'
        mov byte [mode], NONE
        ; B:'s FAT now fills the shared buffer. A:'s open FCB must
        ; still follow A:'s chain into its second cluster.
        mov dx, fcb_a
        mov cx, 3
        mov bl, 17h                     ; records 1..3
        call read_records
        check je, 'I'

        ; --- Ignore while refreshing B:'s own FAT; the next open rereads it ---
        mov dx, fcb_b
        call open_file
        check je, 'J'
        call arm_both
        mov byte [action], IGNORE
        mov dx, fcb_b
        call open_file
        check je, 'K'
        cmp byte [crit_count], 1
        check je, 'L'
        mov byte [mode], NONE
        mov dx, fcb_b
        call open_file
        check je, 'P'
        mov bl, 20h
        mov dx, fcb_b
        mov cx, 4
        call read_records
        check je, 'M'

        mov dx, passed
        mov ah, 9
        int 21h

        ; --- Abort terminates this program and leaves B: usable ---
        mov dx, fcb_a
        call open_file
        check je, 'N'
        call arm_both
        mov byte [action], ABORT
        mov dx, fcb_b
        call open_file
        mov al, 'O'

fail:
        mov [failed+5], al
        mov byte [mode], NONE
        call unhook
        mov dx, failed
        mov ah, 9
        int 21h
        int 20h

arm_both:
        mov byte [crit_count], 0
        mov byte [mode], BOTH
        ret

; DX = FCB. Reset the cursor fields, open, select 512-byte records.
; Returns ZF set on success.
open_file:
        mov bp, dx
        xor ax, ax
        mov di, bp
        add di, 12
        mov cx, 25
        rep stosb
        mov ah, 0fh
        int 21h
        mov word [bp+14], 512
        test al, al
        ret

; DX = FCB, BL = tag. Create four records and close. ZF set on success.
create_file:
        mov bp, dx
        mov ah, 16h
        int 21h
        test al, al
        jnz .done
        mov word [bp+14], 512
        mov cx, 4
.write:
        push cx
        call fill
        mov dx, bp
        mov ah, 15h
        int 21h
        pop cx
        test al, al
        jnz .done
        add bl, 7
        loop .write
        mov dx, bp
        mov ah, 10h
        int 21h
        test al, al
.done:
        ret

; DX = open FCB, BL = tag of the next record, CX = records. ZF set if all match.
read_records:
        mov bp, dx
.read:
        push cx
        mov dx, bp
        mov ah, 14h
        int 21h
        pop cx
        test al, al
        jnz .done
        mov si, dta
        mov ah, bl
        mov dx, 512
.compare:
        cmp [si], ah
        jne .done
        inc si
        inc ah
        dec dx
        jnz .compare
        add bl, 7
        loop .read
        xor al, al
        test al, al
.done:
        ret

fill:
        mov di, dta
        mov al, bl
        mov cx, 512
.byte:
        stosb
        inc al
        loop .byte
        ret

unhook:
        push es
        push ax
        xor ax, ax
        mov es, ax
        cli
        mov ax, [cs:old13]
        mov [es:13h*4], ax
        mov ax, [cs:old13+2]
        mov [es:13h*4+2], ax
        sti
        pop ax
        pop es
        ret

on_disk:
        cmp byte [cs:mode], NONE
        je .chain
        cmp ah, 2
        jne .chain
        cmp dl, 1
        jne .chain
        push ax
        push dx
        mov al, ch
        mov ah, HEADS
        mul ah
        add al, dh
        adc ah, 0
        mov dx, SPT
        mul dx
        mov dl, cl
        and dx, 3fh
        add ax, dx
        dec ax                          ; AX = first LBA of the request
        cmp ax, 1
        jb .pass
        cmp ax, 1+FATSIZ
        jb .fail
        cmp ax, 1+2*FATSIZ
        jae .pass
        inc byte [cs:mirror_hits]
        cmp byte [cs:mode], BOTH
        je .fail
.pass:
        pop dx
        pop ax
.chain:
        jmp far [cs:old13]
.fail:
        pop dx
        pop ax
        push cx                         ; model a partial DMA transfer
        push di
        mov di, bx
        mov al, 0a5h
        mov cx, 512
        cld
        rep stosb
        pop di
        pop cx
        mov ax, 1000h
        stc
        sti
        retf 2

on_critical:
        mov [cs:crit_ax], ax
        mov [cs:crit_di], di
        inc byte [cs:crit_count]
        cmp byte [cs:crit_count], 8     ; never spin on a broken retry path
        ja .abort
        mov al, [cs:action]
        cmp al, ABORT
        je .abort
        cmp al, RETRY
        jne .done
        cmp byte [cs:crit_count], 3
        jb .done
        mov byte [cs:mode], NONE
.done:
        iret
.abort:
        mov byte [cs:mode], NONE
        call unhook
        mov al, ABORT
        iret

%macro fcb 3
%1:     db %2, %3
        times 37-12 db 0
%endmacro

        fcb fcb_a, 1, 'FILEA   BIN'
        fcb fcb_b, 2, 'FILEB   BIN'
        fcb fcb_n, 2, 'NEWB    BIN'
old13       dd 0
mode        db NONE
action      db IGNORE
crit_count  db 0
mirror_hits db 0
crit_ax     dw 0
crit_di     dw 0
passed      db 'RECOVER OK', 13, 10, '$'
failed      db 'FAIL ?', 13, 10, '$'
dta:
