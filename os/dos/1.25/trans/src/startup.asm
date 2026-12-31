; Standalone TRANS.COM entry for MS-DOS 1.25.
;
; A plain .COM is loaded at PSP:0100 with CS=DS=ES=SS=PSP segment.
; The C library startup (clibs cstart) is not linked: it assumes an
; EXE-style image and its segment relocations are invalid in a .COM
; (W1019), so this entry replaces it, following the same pattern as
; hex2bin/src/startup.asm and edlin/src/startup.asm. CS=DS=ES=SS is
; set explicitly so the invariant is local to this file. The stack
; starts at PSP:0fffeh, well above the translator's DGROUP (code and
; the initialized static tables) and well below the 64K COM ceiling.
; Control goes to main_ (the andlang entry emitted by `int main(void)`)
; and INT 20h terminates when main_ returns.
;
; _TEXT is grouped with DGROUP so code and data share one segment,
; which is what the tiny (-0) model generated C assumes: every
; near data reference resolves through DS, and DS must equal CS.
;
; wcc emits an undefined `_cstart_` reference for any translation
; unit that defines `main`, and that reference drags clibs.lib
; (cstart) into the link when the library is named. Defining
; `_cstart_` here resolves it locally and keeps the CRT startup
; out of the link; it aliases `start`. `__acrtused` is the Watcom
; C-runtime marker symbol: defining a one-byte marker here
; resolves any reference to it locally too.
        .286
_TEXT   segment byte public 'CODE'
        assume  cs:_TEXT, ds:DGROUP
        extrn   main_:near
        public  start, _cstart_
        org     100h
_cstart_:
start:
        mov     ax, cs
        mov     ds, ax
        mov     es, ax
        mov     ss, ax
        mov     sp, 0fffeh
        cld
        mov     di, offset DGROUP:bss_begin
        mov     cx, sp
        sub     cx, di
        xor     ax, ax
        rep     stosb
        call    main_
        int     20h
_TEXT   ends

_DATA   segment word public 'DATA'
        assume  ds:DGROUP
        public  __acrtused
__acrtused:
        db      0
_DATA   ends

_BSS    segment word public 'BSS'
bss_begin label byte
_BSS    ends
DGROUP  group   _TEXT, _DATA, _BSS

        end     start
