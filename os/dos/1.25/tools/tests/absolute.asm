; DOS 1.25 INT 25h (absolute read) / INT 26h (absolute write) fixture.
; COM program, loads at PSP:100h with CS=DS=ES=PSP.
;
; The transfer uses DS:BX, and DS is deliberately set to PSP+0x1000
; while ES is left at PSP, so DS and ES differ for every call and the
; fixture checks both segments survive each call. PSP+0x1000 stays
; inside the COM's 64 KiB block but clear of the code at PSP:100h.
; The stack FLAGS word left by RETF is read at [bp-2] (push bp;
; mov bp,sp before the interrupt: the interrupt pushes FLAGS, CS,
; IP below the saved BP) and must still show the CF the fixture set
; before the call, while the live CF after the call must report
; success (clear) or failure (set).
;
; Disk layout on the 1.44M floppy (2880 sectors, 18 per track):
;   LBA 2841     guard sector, filled with 0xAA
;   LBA 2842-44  test range, 3 sectors crossing a track boundary
;                (2842 % 18 == 14, so sectors 14..17 then 0..1)
;   LBA 2845     guard sector, filled with 0xAA
;   LBA 2879     invalid-range probe: CX=2 runs past the last sector
; The write buffer pattern is byte[k] = (17 + 31*k) & 0xFF.
; Success prints 'ABS OK' and terminates; any failure prints 'X'.

        bits 16
        org 100h

start:
        mov [cs:psp_seg], cs
        ; DS = PSP+0x1000 (transfer segment), ES = PSP.
        mov ax, cs
        add ax, 0x1000
        mov ds, ax
        push cs
        pop es

        ; --- guard LBA 2841: fill DS:0 with 0xAA, write 1 sector ---
        push ds
        pop es
        mov di, 0
        mov al, 0xAA
        mov cx, 512
        rep stosb
        push cs
        pop es
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0
        mov cx, 1
        mov dx, 2841
        int 26h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs

        ; --- guard LBA 2845: same buffer, write 1 sector ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0
        mov cx, 1
        mov dx, 2845
        int 26h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs

        ; --- fill write buffer DS:0, 1536 bytes, pattern 17 + 31*k ---
        push ds
        pop es
        xor di, di
        mov al, 17
.fill:
        stosb
        add al, 31
        cmp di, 1536
        jb .fill
        push cs
        pop es

        ; --- write 3 sectors at LBA 2842 (crosses a track) ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0
        mov cx, 3
        mov dx, 2842
        int 26h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs

        ; --- read them back into DS:0x600 ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0x600
        mov cx, 3
        mov dx, 2842
        int 25h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs

        ; --- compare write buffer (DS:0) with read buffer (DS:0x600) ---
        push ds
        pop es
        mov si, 0
        mov di, 0x600
        mov cx, 1536
        cld
        repe cmpsb
        jne fail
        ; Restore ES = PSP for the remaining calls.
        push cs
        pop es

        ; --- guard LBA 2841 still all 0xAA? ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0xC00
        mov cx, 1
        mov dx, 2841
        int 25h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs
        mov si, 0xC00
        mov cx, 512
.scan_aa1:
        cmp byte [si], 0xAA
        jne fail
        inc si
        loop .scan_aa1

        ; --- guard LBA 2845 still all 0xAA? ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0xC00
        mov cx, 1
        mov dx, 2845
        int 25h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs
        mov si, 0xC00
        mov cx, 512
.scan_aa2:
        cmp byte [si], 0xAA
        jne fail
        inc si
        loop .scan_aa2

        ; --- invalid range: LBA 2879 with CX=2 runs past the end ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0
        mov cx, 2
        mov dx, 2879
        int 26h
        jnc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs

        ; --- LBA 2879 must still be all zero (no partial write) ---
        stc
        push bp
        mov bp, sp
        mov ax, 0
        mov bx, 0xC00
        mov cx, 1
        mov dx, 2879
        int 25h
        jc fail
        mov ax, [bp-2]
        pop bp
        test ax, 1
        jz fail
        call check_segs
        mov si, 0xC00
        mov cx, 512
.scan_zero:
        cmp byte [si], 0
        jne fail
        inc si
        loop .scan_zero

        push ds
        push cs
        pop ds
        mov dx, success
        mov ah, 9
        int 21h
        pop ds
        int 20h

fail:
        push cs
        pop ds
        mov dl, 'X'
        mov ah, 2
        int 21h
        int 20h

; ES must be PSP and DS must be PSP+0x1000.
check_segs:
        mov ax, es
        cmp ax, [cs:psp_seg]
        jne fail
        mov ax, ds
        sub ax, [cs:psp_seg]
        cmp ax, 0x1000
        jne fail
        ret

psp_seg dw 0
success db 'ABS OK$'
