; Entry for the transient part of COMMAND.COM.
;
; The resident part (resident.asm) far-jumps to offset 100h of the
; transient segment at the end of memory. Offsets 0-FFh are a parameter
; area laid out like a PSP: NEWBASE copies the command tail and the two
; default FCBs from it.
;
; A loaded .COM does not have cleared BSS, and a program may have written
; over it, so every entry clears BSS and the stack. State that has to
; survive a program lives in the resident part.
;
; _TEXT is grouped with DGROUP because the tiny (-0) model code generated
; for main.and resolves near data through DS, which must equal CS.
; Defining _cstart_ and __acrtused keeps the Watcom C startup out of the
; link; its segment relocations are invalid in a .COM.
;
; link-command.sh defines TRANS_SIZE.
        .8086
_TEXT   segment byte public 'CODE'
        assume  cs:DGROUP, ds:DGROUP
        extrn   main_:near
        public  start, _cstart_, bss_begin
        org     100h
_cstart_:
start:
        jmp     near ptr init
        jmp     near ptr launch

; main.and far-calls this (TPA_DTA, 106h) to set the disk transfer address to
; the offset at 4Ah in the program segment, which the compiled INT 21h call
; cannot do because it always passes its own DS. Every register is preserved.
tpa_dta:
        push    ax
        push    dx
        push    ds
        mov     dx, ds:[4ah]
        mov     ds, ds:[4]
        mov     ah, 1ah
        int     21h
        pop     ds
        pop     dx
        pop     ax
        retf

; main.and jumps here (LAUNCH, 103h) to start a program, with SS, SP, CS, IP
; and AX stored at offset 40h of the parameter area. Compiled code cannot make
; this switch: it keeps temporaries at [bp-n], which would be written into the
; program once SS changes. DS and ES become the program segment, at offset 4.
launch:
        mov     dx, ds:[4]
        mov     bx, ds:[44h]
        mov     cx, ds:[46h]
        mov     ax, ds:[48h]
        cli
        mov     ss, ds:[40h]
        mov     sp, ds:[42h]
        sti
        push    bx
        push    cx
        mov     ds, dx
        mov     es, dx
        retf

init:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, TRANS_SIZE
        mov     ds, ax
        mov     es, ax
        sti
        cld
        mov     di, offset DGROUP:bss_begin
        mov     cx, TRANS_SIZE
        sub     cx, di
        xor     ax, ax
        rep     stosb
        call    main_
        int     20h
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
