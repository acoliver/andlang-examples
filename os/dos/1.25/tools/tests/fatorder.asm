; Allocation and write-order probe, run unchanged on the kernel built from
; MSDOS.ASM and on the AndLang kernel. B: is the 320 KB disk made by
; fatorder.pl. An INT 13h hook traces each sector written to B: and can fail
; a sector range; an INT 24h handler traces its arguments and gives a chosen
; reply. Everything goes to the QEMU debug console:
;   wNNNN  sector written          eAAAA,SSSS,CCCC  INT 24h AX, DX, DI
;   after each call: AL, CX, FCB size, DEVID, first cluster, changed links
        cpu 8086
        bits 16
        org 100h
MAXCLUS equ 316

%macro say 1
        call print
        db 10, %1, ' ', 0
%endmacro
%macro dos 2                            ; function, FCB
        mov ah, %1
        mov dx, %2
        call fcb_call
%endmacro
%macro block 5                          ; function, FCB, record size, record, count
        mov word [%2+14], %3
        mov word [%2+33], %4
        mov word [%2+35], 0
        mov cx, %5
        dos %1, %2
%endmacro
%macro fault 4                          ; function, first, last, reply
        mov byte [fault_fn], %1
        mov word [fault_lo], %2
        mov word [fault_hi], %3
        mov byte [reply], %4
%endmacro
%macro absolute_call 2                  ; vector, sector
        mov ax, 1
        mov bx, [dta]
        mov cx, 1
        mov dx, %2
        mov si, 0ad7h
        push si
        popf
        int %1
        pushf
        pop word [live]
        pop word [saved]
        call show_flags
%endmacro

start:
        cld
        mov ax, cs                      ; align the DTA to a physical sector
        mov cl, 4
        shl ax, cl
        and ax, 511
        mov bx, ax
        add ax, area + 511
        and ax, 0fe00h
        sub ax, bx
        mov [dta], ax
        call fill
        mov dx, on_critical
        mov ax, 2524h
        int 21h
        push es
        xor ax, ax
        mov es, ax
        cli
        mov ax, [es:13h*4]
        mov [old13], ax
        mov ax, [es:13h*4+2]
        mov [old13+2], ax
        mov word [es:13h*4], on_disk
        mov [es:13h*4+2], cs
        sti
        pop es
        mov dx, [dta]
        mov ah, 1ah
        int 21h
        call changes                    ; first snapshot
        say 'BEGIN'

        say 'append-open'
        dos 0fh, old
        say 'append-1'
        block 28h, old, 1024, 1, 1
        say 'append-3'
        block 28h, old, 1024, 2, 3
        say 'append-close'
        dos 10h, old

        say 'new-create'
        dos 16h, new
        mov word [new+14], 128
        mov cx, 9
.seq:   push cx
        say 'new-write'
        dos 15h, new
        pop cx
        loop .seq
        say 'big-open'
        dos 0fh, big
        say 'big-read-partial'
        block 27h, big, 128, 1, 1
        say 'new-close'
        dos 10h, new

        say 'dirty-write'
        block 28h, big, 10, 0, 1
        say 'dirty-reset'
        dos 0dh, big
        say 'dirty-close'
        dos 10h, big

        say 'span-write'
        block 28h, big, 700, 1, 2
        say 'span-close'
        dos 10h, big
        say 'truncate'
        block 28h, big, 1024, 1, 0
        say 'truncate-close'
        dos 10h, big
        say 'extend'
        block 28h, big, 1024, 3, 0
        say 'extend-close'
        dos 10h, big

        say 'full-create'
        dos 16h, full
        say 'full-write'
        block 28h, full, 512, 0, 40
        say 'full-write-2'
        block 28h, full, 512, 0, 2
        say 'full-again'
        block 28h, full, 512, 2, 38
        say 'full-sequential'
        mov word [full+12], 3
        dos 15h, full
        say 'full-extend'
        block 28h, full, 512, 40, 0
        say 'full-close'
        dos 10h, full
        say 'full-delete'
        dos 13h, full
        say 'new-delete'
        dos 13h, wild
        say 'old-recreate'
        dos 16h, old
        say 'old-close'
        dos 10h, old

        say 'bad-start-delete'
        dos 13h, bad
        say 'bad-start-create'
        dos 16h, bad2
        say 'hurt-open'
        dos 0fh, hurt
        say 'hurt-read'
        block 27h, hurt, 1024, 0, 2
        say 'hurt-delete'
        dos 13h, hurt
        ; After INT 24h returns, MSDOS.ASM also frees link F00h, past the end
        ; of the FAT. That word can lie in this buffer. The port skips it.
        call fill

        mov byte [kind], 3
        call fault_writes
        ; Again with VERIFY on, failing the read that checks each write. The
        ; two BIOS layers repeat a failed run differently, so the sector trace
        ; is off; INT 24h calls, results and the final disks still must match.
        say 'verify'
        mov ax, 2e01h
        mov dl, 0
        int 21h
        mov byte [kind], 4
        mov byte [quiet], 1
        call fault_writes
        mov byte [quiet], 0
        mov ax, 2e00h
        mov dl, 0
        int 21h
        jmp near .verified

fault_writes:
        mov si, faults
.fault: lodsw
        cmp ax, -1
        je .done
        mov [lo], ax
        lodsw
        mov [hi], ax
        push si
        mov si, replies
.reply: lodsb
        cmp al, -1
        je .replied
        push si
        mov [try], al
        call fault_write
        pop si
        jmp short .reply
.replied:
        pop si
        jmp short .fault
.done:  ret

start.verified:
        mov si, replies
.read:  lodsb
        cmp al, -1
        je .reads_done
        push si
        mov [try], al
        call fault_read
        pop si
        jmp short .read
.reads_done:
        mov si, replies
.fats:  lodsb
        cmp al, -1
        je .fats_done
        push si
        mov [try], al
        call fault_fat
        pop si
        jmp short .fats
.fats_done:

        say 'absolute-read'
        absolute_call 25h, 1
        say 'absolute-write'
        absolute_call 26h, 639
        fault 2, 1, 1, 0
        say 'absolute-read-fault'
        absolute_call 25h, 1
        fault 3, 639, 639, 0
        say 'absolute-write-fault'
        absolute_call 26h, 639
        mov byte [fault_fn], 0
        mov ah, 0dh
        int 21h
        say 'END'
        xor ax, ax
        mov es, ax
        cli
        mov ax, [old13]
        mov [es:13h*4], ax
        mov ax, [old13+2]
        mov [es:13h*4+2], ax
        sti
        mov al, 0
        out 0f4h, al
        int 20h

; Fill the DTA with the same bytes wherever the probe is loaded.
fill:
        push cs
        pop es
        mov di, [dta]
        mov cx, 20480
.next:  mov ax, di
        sub ax, [dta]
        xor al, ah
        add al, 37h
        stosb
        loop .next
        ret

; Print the live CF and the FLAGS that INT 25h and INT 26h leave on the stack.
show_flags:
        mov ax, [live]
        and ax, 1
        call hex16
        call space
        mov ax, [saved]
        and ax, 0ed5h
        jmp hex16

; Read with faults in the directory and in the data area, and [try] as the
; INT 24h reply. Opening a file on A: first replaces the directory buffer.
fault_read:
        say 'read-fault'
        mov al, [try]
        call hex8
        mov byte [fault_fn], 0
        say 'r-other'
        dos 0fh, other
        mov al, [try]
        mov [reply], al
        mov word [fault_lo], 3
        mov word [fault_hi], 3
        mov byte [fault_fn], 2
        say 'r-open'
        dos 0fh, big
        mov byte [fault_fn], 0
        say 'r-other'
        dos 0fh, other
        say 'r-reopen'
        dos 0fh, big
        mov word [fault_lo], 0cfh
        mov word [fault_hi], 0cfh
        call fill
        mov byte [fault_fn], 2
        say 'r-whole'
        block 27h, big, 512, 0, 2
        call sum
        call fill
        mov byte [fault_fn], 2
        say 'r-partial'
        block 27h, big, 100, 5, 1
        call sum
        mov byte [fault_fn], 0
        ret

; Every read of both FATs of B: fails, with [try] as the INT 24h reply, and
; the program carries on. The report after each call asks for the FAT again.
%macro bad_fats 0
        mov al, [try]
        mov [reply], al
        mov word [fault_lo], 1
        mov word [fault_hi], 2
        mov byte [fault_fn], 2
%endmacro
fault_fat:
        say 'fat-fault'
        mov al, [try]
        call hex8
        mov byte [fault_fn], 0
        say 't-open'
        dos 0fh, big
        bad_fats
        say 't-open-bad'
        dos 0fh, big
        bad_fats
        say 't-read'
        block 27h, big, 512, 0, 6
        call sum
        bad_fats
        say 't-create'
        dos 16h, flt
        bad_fats
        say 't-write'
        block 28h, flt, 512, 0, 3
        bad_fats
        say 't-close'
        dos 10h, flt
        bad_fats
        say 't-delete'
        dos 13h, flt
        mov byte [fault_fn], 0
        say 't-reset'
        dos 0dh, flt
        ; The same after the FAT of A: was the last one used.
        push ds
        mov ah, 1bh
        int 21h
        pop ds
        bad_fats
        say 't-switch-open'
        dos 0fh, big
        mov byte [fault_fn], 0
        say 't-switch-read'
        block 27h, big, 512, 0, 6
        call sum
        ret

; Print a checksum of the first 1024 bytes of the DTA.
sum:
        call space
        mov si, [dta]
        mov cx, 1024
        xor bx, bx
.next:  lodsb
        mov ah, 0
        rol bx, 1
        add bx, ax
        loop .next
        mov ax, bx
        jmp hex16

; Create, write two sectors, close and delete a file with writes ([kind]=3)
; or write checks ([kind]=4) of sectors [lo]..[hi] failing and [try] as the
; INT 24h reply.
fault_write:
        say 'fault'
        mov ax, [lo]
        call hex16
        mov al, [try]
        call hex8
        say 'f-create'
        dos 16h, flt
        mov al, [try]
        mov [reply], al
        mov ax, [lo]
        mov [fault_lo], ax
        mov ax, [hi]
        mov [fault_hi], ax
        mov al, [kind]
        mov [fault_fn], al
        say 'f-write'
        block 28h, flt, 512, 0, 2
        say 'f-partial'
        block 28h, flt, 100, 11, 1
        say 'f-close'
        dos 10h, flt
        mov byte [fault_fn], 0
        say 'f-reset'
        dos 0dh, flt
        say 'f-delete'
        dos 13h, flt
        ret

; AH = function, DX = FCB, CX = count. Report the results.
fcb_call:
        mov [fcb], dx
        mov [func], ah
        int 21h
        push cx
        call space
        call hex8
        pop cx
        cmp byte [func], 27h
        jb .fcb
        call space
        mov ax, cx
        call hex16
.fcb:   mov bx, [fcb]
        cmp byte [func], 13h
        je changes
        cmp byte [func], 0dh
        je changes
        call space
        mov ax, [bx+18]
        call hex16
        mov ax, [bx+16]
        call hex16
        call space
        mov al, [bx+24]
        call hex8
        call space
        mov ax, [bx+25]
        call hex16

; Print each FAT link of B: that changed since the last call.
changes:
        push ds
        mov dl, 2
        mov ah, 1ch
        int 21h
        mov si, bx
        mov di, fat
        push cs
        pop es
        mov cx, 256
        rep movsw
        pop ds
        mov bx, 2
.next:  mov si, fat
        call link
        mov di, ax
        mov si, shown
        call link
        cmp ax, di
        je .same
        call space
        mov ax, bx
        call hex16
        mov al, '='
        out 0e9h, al
        mov ax, di
        call hex16
.same:  inc bx
        cmp bx, MAXCLUS
        jbe .next
        mov si, fat
        mov di, shown
        mov cx, 256
        rep movsw
        ret

; AX = link of cluster BX in the FAT at SI.
link:
        push cx
        push si
        add si, bx
        mov ax, bx
        shr ax, 1
        pushf
        add si, ax
        popf
        mov ax, [si]
        jnc .even
        mov cl, 4
        shr ax, cl
.even:  and ax, 0fffh
        pop si
        pop cx
        ret

print:
        pop si
.next:  cs lodsb
        or al, al
        jz .done
        out 0e9h, al
        jmp short .next
.done:  jmp si

space:
        push ax
        mov al, ' '
        out 0e9h, al
        pop ax
        ret
hex16:
        push ax
        mov al, ah
        call hex8
        pop ax
hex8:
        push ax
        push cx
        mov cl, 4
        shr al, cl
        pop cx
        call .digit
        pop ax
.digit: push ax
        and al, 0fh
        add al, '0'
        cmp al, '9'
        jbe .out
        add al, 7
.out:   out 0e9h, al
        pop ax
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
        push cx
        push dx
        mov bx, ax                      ; BH = function, BL = count
        mov al, ch
        shl al, 1
        add al, dh
        mov ah, 8
        mul ah
        and cx, 3fh
        add ax, cx
        dec ax                          ; AX = first sector
        cmp byte [cs:fault_fn], 4
        je .check
        cmp bh, [cs:fault_fn]
        jne .good
.range: cmp ax, [cs:fault_hi]
        ja .good
        mov cl, bl
        mov ch, 0
        add cx, ax
        cmp cx, [cs:fault_lo]
        jbe .good
        pop dx
        pop cx
        pop bx
        pop ax
        mov ax, 0ff00h
        stc
        sti
        retf 2
; A read inside the last range written checks that write.
.check: cmp bh, 2
        jne .good
        cmp ax, [cs:wrote_lo]
        jb .other
        cmp ax, [cs:wrote_hi]
        jbe .range
.other: mov word [cs:wrote_lo], -1
.good:  cmp bh, 3
        jne .pass
        mov cl, bl
        mov ch, 0
        mov [cs:wrote_lo], ax
        add ax, cx
        dec ax
        mov [cs:wrote_hi], ax
        mov ax, [cs:wrote_lo]
        cmp byte [cs:quiet], 0
        jne .pass
.trace: push ax
        mov al, 'w'
        out 0e9h, al
        pop ax
        call hex16
        call space
        inc ax
        loop .trace
.pass:  pop dx
        pop cx
        pop bx
        pop ax
.chain: jmp far [cs:old13]

on_critical:
        push ax
        mov al, 'e'
        out 0e9h, al
        pop ax
        push ax
        call hex16
        test ah, 80h                    ; DX means nothing for a bad FAT
        jnz .code
        mov al, ','
        out 0e9h, al
        mov ax, dx
        call hex16
.code:  mov al, ','
        out 0e9h, al
        mov ax, di
        call hex16
        call space
        pop ax
        mov al, [cs:reply]
        cmp al, 1
        jne .done
        mov byte [cs:fault_fn], 0       ; Retry succeeds
.done:  iret

%macro file 2
%1      db 2, %2
        times 25 db 0
%endmacro
        file old,  'OLD     DAT'
        file new,  'NEW     DAT'
        file wild, '?EW     DAT'
        file big,  'BIG     DAT'
        file full, 'FULL    DAT'
        file bad,  'BAD     DAT'
        file bad2, 'BAD2    DAT'
        file hurt, 'HURT    DAT'
        file flt,  'FAULT   DAT'
other   db 1, 'NONE    DAT'
        times 25 db 0
faults  dw 10, 639, 3, 9, 1, 1, 2, 2    ; data, directory, FAT, second FAT
        dw 7bh, 7bh, -1                 ; second sector of a two-sector write
replies db 0, 1, 3, -1
fault_fn db 0
reply   db 0
try     db 0
func    db 0
fault_lo dw 0
fault_hi dw 0
wrote_lo dw -1
wrote_hi dw 0
kind    db 0
quiet   db 0
lo      dw 0
hi      dw 0
fcb     dw 0
dta     dw 0
live    dw 0
saved   dw 0
old13   dd 0
        absolute $
area    resb 512 + 20480                ; first, to take the stray write noted above
fat     resb 512
shown   resb 512
