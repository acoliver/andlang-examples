; Resident part of COMMAND.COM for MS-DOS 1.25.
;
; COMMAND.COM is this image followed by the transient image. The kernel
; loads both at PSP:0100. The first entry copies the transient part to the
; end of memory, where programs may overwrite it, and then clears the
; resident BSS and stacks that it was loaded over.
;
; RES_SIZE covers the PSP, code, data and two 512-byte stacks. Programs
; load directly above it. The INT 24h stack is separate because a disk
; error can arrive while the resident stack is reloading the transient part.
;
; link-command.sh defines RES_SIZE, TRANS_SIZE, TRANS_OFF and TRANS_LEN.
        .8086
_TEXT   segment byte public 'CODE'
        assume  cs:DGROUP, ds:DGROUP
        extrn   main_:near
        public  start, _cstart_, resume_shell, bss_begin, int86x_
        org     100h
_cstart_:
start:
        jmp     near ptr init

; Shared with the transient part at fixed offsets. Keep these in step with
; the RES_* constants in resident.and and main.and.
        org     104h
tpa     dw      0                       ; 104h: program segment
transeg dw      0                       ; 106h: transient segment
transoff dw     TRANS_OFF               ; 108h: offset in COMMAND.COM
translen dw     TRANS_LEN               ; 10Ah: length, whole 128-byte records
first   db      1                       ; 10Ch: startup not yet run
batch   db      0                       ; 10Dh: batch job active
critsp  dw      RES_SIZE - 512          ; 10Eh: INT 24h stack
cursum  dw      0                       ; 110h: sum of the transient part
again   db      0                       ; 112h: main_ wants another pass
        db      0
batfcb  db      37 dup (0)              ; 114h
batargs db      128 dup (0)             ; 139h

init:
        cld
        mov     ax, cs
        mov     ds, ax
        mov     ax, ds:[2]
        sub     ax, TRANS_SIZE / 16
        mov     transeg, ax
        mov     es, ax
        mov     si, TRANS_OFF + 100h
        mov     di, 100h
        mov     cx, TRANS_LEN
        rep     movsb
        mov     ax, cs
        mov     es, ax
        add     ax, RES_SIZE / 16
        mov     tpa, ax
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, RES_SIZE
        sti
        mov     di, offset DGROUP:bss_begin
        mov     cx, RES_SIZE
        sub     cx, di
        xor     ax, ax
        rep     stosb

; INT 22h. Terminated programs, Ctrl-C and INT 27h all return here.
resume_shell:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, RES_SIZE
        mov     ds, ax
        mov     es, ax
        sti
        cld
        mov     dx, offset DGROUP:resume_shell
        mov     ax, 2522h
        int     21h
verify:
        mov     ds, transeg
        mov     si, 100h
        mov     cx, TRANS_LEN / 2
        xor     bx, bx
sum_word:
        lodsw
        add     bx, ax
        loop    sum_word
        mov     dx, 100h
        mov     ah, 1ah
        int     21h
        mov     ax, cs
        mov     ds, ax
        mov     cursum, bx
        call    main_
        cmp     again, 0
        jne     verify
        mov     ax, transeg
        push    ax
        mov     ax, 100h
        push    ax
        retf

; int int86x(int nr, const union REGS *in, union REGS *out, struct SREGS *seg)
; in AX, DX, BX, CX. The Watcom library version carries a stub for every
; interrupt number, about 1 KB. This one patches the INT instruction. A nested
; call from the INT 24h handler is safe because the number is used only once.
int86x_:
        push    si
        push    di
        push    bp
        push    ds
        push    es
        push    bx
        push    cx
        mov     byte ptr cs:int_number, al
        mov     si, dx
        mov     di, cx
        mov     es, [di]
        push    word ptr [di+6]
        mov     ax, [si]
        mov     bx, [si+2]
        mov     cx, [si+4]
        mov     dx, [si+6]
        mov     di, [si+10]
        mov     si, [si+8]
        pop     ds
        db      0cdh
int_number db   0
        push    es
        push    ds
        push    di
        pushf
        mov     bp, sp
        push    cs
        pop     ds
        cld
        mov     di, [bp+10]
        mov     [di], ax
        mov     [di+2], bx
        mov     [di+4], cx
        mov     [di+6], dx
        mov     [di+8], si
        pop     cx
        and     cx, 1
        mov     [di+12], cx
        pop     word ptr [di+10]
        mov     bx, [bp+8]
        pop     word ptr [bx+6]
        pop     word ptr [bx]
        pop     cx
        pop     bx
        pop     es
        pop     ds
        pop     bp
        pop     di
        pop     si
        ret
_TEXT   ends

_DATA   segment word public 'DATA'
        public  __acrtused
__acrtused:
        db      0
_DATA   ends

_BSS    segment word public 'BSS'
bss_begin label byte
_BSS    ends

DGROUP  group   _TEXT, _DATA, _BSS

        end     start
