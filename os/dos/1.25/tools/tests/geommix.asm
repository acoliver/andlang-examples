; Mixed-format probe. A: is the 1.44 MB boot disk, B: another format given by
; -DBSPT and -DBTOTAL. The first boot interleaves FCB writes and INT 26h
; transfers between the drives; a later boot finds A:GEOMA.BIN and verifies.
; -DRAWONLY limits B: to INT 25h/26h, for a disk without a filesystem.
        bits 16
        org 100h

RECORDS equ 64
ASPT    equ 18
ATOTAL  equ 2880
; Three sectors starting one before the last track.
AFIRST  equ ATOTAL - ASPT - 1
BFIRST  equ BTOTAL - BSPT - 1

start:
        mov dx, dta
        mov ah, 1ah
        int 21h
        ; GEOMA.BIN exists only after the first boot.
        mov dx, fcb_a
        mov ah, 0fh
        int 21h
        test al, al
        jz verify

        mov dx, fcb_a
        mov ah, 16h
        call dos_ok
%ifndef RAWONLY
        mov dx, fcb_b
        mov ah, 16h
        call dos_ok
%endif
        mov word [fcb_a+14], 512
        mov word [fcb_b+14], 512
        mov word [record], 0
.write:
        mov bl, 40h
        call fill_record
        mov dx, fcb_a
        mov ah, 15h
        call dos_ok
%ifndef RAWONLY
        mov bl, 80h
        call fill_record
        mov dx, fcb_b
        mov ah, 15h
        call dos_ok
%endif
        inc word [record]
        cmp word [record], RECORDS
        jb .write
        mov dx, fcb_a
        mov ah, 10h
        call dos_ok
%ifndef RAWONLY
        mov dx, fcb_b
        mov ah, 10h
        call dos_ok
%endif

        ; Absolute writes to both drives, each across a track boundary.
        mov bl, 50h
        mov dx, AFIRST
        mov cx, 3
        call fill_sectors
        xor al, al
        int 26h
        call abs_ok
        mov bl, 90h
        mov dx, BFIRST
        mov cx, 3
        call fill_sectors
        mov al, 1
        int 26h
        call abs_ok
        call check_raw
        mov dx, wrote
        jmp done

verify:
        mov byte [stage], 'V'
        ; The first access to B: after this cold boot is INT 25h.
        call check_raw
        mov dx, fcb_a
        mov ah, 0fh
        call dos_ok
%ifndef RAWONLY
        mov dx, fcb_b
        mov ah, 0fh
        call dos_ok
%endif
        mov word [fcb_a+14], 512
        mov word [fcb_b+14], 512
        mov byte [fcb_a+32], 0
        mov byte [fcb_b+32], 0
        mov word [record], 0
.read:
%ifndef RAWONLY
        mov bl, 80h
        mov dx, fcb_b
        call check_record
%endif
        mov bl, 40h
        mov dx, fcb_a
        call check_record
        inc word [record]
        cmp word [record], RECORDS
        jb .read
        mov dx, verified
done:
        mov ah, 9
        int 21h
        int 20h

check_raw:
        mov bl, 90h
        mov dx, BFIRST
        mov al, 1
        call check_sectors
        mov bl, 50h
        mov dx, AFIRST
        xor al, al
        call check_sectors
        ret

dos_ok:
        int 21h
        test al, al
        jnz fail
        ret

abs_ok:
        pop bp                          ; our return address
        jc fail
        add sp, 2                       ; FLAGS left by INT 25h/26h
        push cs
        pop ds
        push cs
        pop es
        jmp bp

fail:
        push cs
        pop ds
        mov al, [step]
        mov [failed+7], al
        mov al, [stage]
        mov [failed+5], al
        mov dx, failed
        jmp done

; BL = tag; record byte[j] = tag + 7*record + j.
fill_record:
        inc byte [step]
        mov al, [record]
        mov ah, 7
        mul ah
        add al, bl
        mov di, dta
        mov cx, 512
.byte:
        stosb
        inc al
        loop .byte
        ret

; DX = FCB, BL = tag.
check_record:
        push dx
        call fill_record
        mov si, dta
        mov di, expected
        mov cx, 512
        rep movsb
        pop dx
        mov ah, 14h
        call dos_ok
        mov si, dta
        mov di, expected
        mov cx, 512
        repe cmpsb
        jne fail
        ret

; BL = tag, DX = LBA, CX = count. Sector byte[j] = tag + LBA + j.
; Leaves DS:BX, CX and DX ready for INT 26h.
fill_sectors:
        push cx
        push dx
        mov di, dta
.sector:
        mov al, dl
        add al, bl
        push cx
        mov cx, 512
.byte:
        stosb
        inc al
        loop .byte
        pop cx
        inc dx
        loop .sector
        pop dx
        pop cx
        mov bx, dta
        ret

; AL = drive, BL = tag, DX = first of three sectors.
check_sectors:
        inc byte [step]
        push ax
        mov cx, 3
        call fill_sectors
        mov si, dta
        mov di, expected
        push cx
        mov cx, 3*512
        rep movsb
        mov di, dta
        mov cx, 3*512
        xor al, al
        rep stosb
        pop cx
        pop ax
        int 25h
        call abs_ok
        mov si, dta
        mov di, expected
        mov cx, 3*512
        repe cmpsb
        jne fail
        ret

%macro fcb 3
%1:     db %2, %3
        times 37-12 db 0
%endmacro

        fcb fcb_a, 1, 'GEOMA   BIN'
        fcb fcb_b, 2, 'GEOMB   BIN'
record   dw 0
stage    db 'W'
step     db '0'
wrote    db 'GEOM WROTE$'
verified db 'GEOM VERIFIED$'
failed   db 'FAIL ? ?$'
dta:
expected equ dta + 3*512
