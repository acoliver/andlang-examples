; Standalone COMMAND.COM entry for MS-DOS 1.25.
;
; A plain .COM is loaded at PSP:0100 with CS=DS=ES=SS=PSP segment and
; SP near the top of the conventional memory block. The C library
; startup (clibs cstart) is not linked: it assumes an EXE-style image
; and its segment relocations are invalid in a .COM (W1019), so this
; entry replaces it. CS=DS=ES=SS is already the case at load, but it
; is set explicitly so the invariant is local to this file rather
; than inherited from the loader. The shell stack starts at PSP:9000h;
; its transient child PSP is placed above that stack. Control goes to main_
; (the andlang entry emitted by `int main(void)`) and
; INT 20h terminates when main_ returns.
;
; _TEXT is grouped with DGROUP so code and data share one segment,
; which is what the tiny (-0) model generated C assumes: every
; near data reference in command.c resolves through DS, and DS
; must equal CS for a .COM.
;
; wcc emits an undefined `_cstart_` reference for any translation
; unit that defines `main` (command.c ends with `int main(void)`),
; and that reference is what drags clibs.lib(cstart) into the link
; when the library is named. Defining `_cstart_` here resolves it
; locally and keeps the CRT startup out of the link; it aliases
; `start`, so entry through either symbol reaches the same code.
; `__acrtused` is the Watcom C-runtime marker symbol: if wcc emits
; a reference to it, the linker would otherwise pull the CRT
; startup object to satisfy it. Defining a one-byte marker here
; resolves that reference locally too.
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
        mov     sp, 9000h
        mov     dx, offset resume_shell
        mov     ax, 2522h
        int     21h
        jmp     short enter_shell
resume_shell:
; INT 23h (Ctrl-C) far-jumps here through INT 22h; both entry points
; share this restore-and-reenter stub.
ctrlc_shell:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, 9000h
        mov     ds, ax
        mov     es, ax
        sti
enter_shell:
        cld
        call    main_
        int     20h
_TEXT   ends

_DATA   segment word public 'DATA'
        assume  ds:DGROUP
        public  __acrtused
__acrtused:
        db      0
_DATA   ends

DGROUP  group   _TEXT, _DATA

        end     start
