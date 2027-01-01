; DOS 1.25 bare-metal boot sector (FAT12 floppy, 1.44 MB image).
cpu 8086
;
; The kernel is a Watcom memory image loaded HIGH at 0x1000:0 (linear
; 0x10000). Loading straight onto 0:0 would overwrite the IVT while
; SeaBIOS's floppy path still needs IRQ6 to complete. The engine walks
; the FAT chain into 0x1000:0 and .load_done runs the image in place.
;
; The kernel image overwrites this sector at 7C00h, so the boot sector
; copies a self-contained load engine to 0:C000h, above the image,
; and jumps there.
;
; Addressing rules (each cost a debugging session):
;   * The copy below runs with DS=0. Under `org 7C00h` a label such as
;     `engine` is the FULL address 0x7C00+off, so with DS=0x7C0 the source
;     would be 0x7C00+0x7C63 = garbage. With DS=0, [0:engine] is correct.
;   * The engine runs with DS=0xC00 (block base). Because labels are ORG
;     addresses, an engine variable is referenced as [D(var)] where
;     D(x) = (x - engine): the block-relative offset. [DS:D(var)] then hits
;     0xC000 + off, the copied variable. Using a bare [var] would add 0x7C00.
;   * rep movsb copies [DS:SI] -> [ES:DI]; repe cmpsb compares [DS:SI] vs
;     [ES:DI]. Buffer reads (root @0xA800, FAT @0xB000) and int 13h use
;     ES=0, so they need an explicit es: override on the memory operand.
;
; Assembled with: nasm -f bin -o boot.bin boot.asm   (must be exactly 512 B)
org 7C00h
bits 16
%define D(x) (x - engine)

    db 0xEB, 0x3C, 0x90
    times 59 db 0            ; BPB (offsets 3-61), filled by mkboot.py

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0BFFFh         ; stack in the gap below the engine; the image
                           ; loads at linear 0x10000, above the boot stack
    cld

    ; Copy the load engine to 0:C000 and jump there. DS stays 0 (see header).
    xor di, di
    mov di, 0C000h
    mov si, engine
    mov cx, engine_len
    rep movsb
    jmp 0:0C000h             ; CS=0, IP=0xC000 -> engine entry

; ============================================================================
; Load engine. Relocated to 0:C000, entered with CS=0, DS=0xC00.
; ============================================================================
engine:
    mov ax, 0C00h
    mov ds, ax
    xor ax, ax
    mov es, ax                ; ES=0 for buffers and int 13h

    ; Geometry hardcoded for the tools/mkboot.py 1.44 MB image:
    ; reserved=1, nfat=2, sectfat=9, rootent=224 -> rootsec=14,
    ; firrec=19, firstdata=33, spt=2 (sectors/cluster), 512 B sectors.

    ; --- search root for "DOS125  " ---
.rs_sector:
    mov ax, [D(secnum_buf)]
    add ax, 19                ; firrec
    mov [D(lba_buf)], ax
    mov word [D(bufoff_buf)], 0A800h
    mov byte [D(sectcnt_buf)], 1
    call read_sector

    ; Scan 16 entries x 32 B. cmpsb compares [DS:SI] (target) vs [ES:DI] (buf).
    xor bx, bx                ; bx = entry offset within the root sector
    mov cx, 16
.rs_entry:
    push cx
    mov di, bx
    add di, 0A800h             ; [ES:DI] = root entry
    mov si, D(target_name)    ; [DS:SI] = target
    mov cx, 8
    repe cmpsb
    pop cx
    jne .rs_next
    ; Match: cluster at entry+26, size at entry+28. cmpsb left DI at
    ; entry+8; read [ES:DI+18] / [ES:DI+20].
    mov ax, [es:di + 18]
    mov [D(curclus_buf)], ax
    mov ax, [es:di + 20]
    mov [D(filesz_buf)], ax
    jmp .load_loop
.rs_next:
    add bx, 32
    loop .rs_entry
    inc word [D(secnum_buf)]
    cmp word [D(secnum_buf)], 14
    jb .rs_sector
    jmp disk_error

; --- FAT-walk load loop (next-cluster inlined; even/odd FAT12). ---
; Data lands at 0x1000:0 (linear 0x10000); FAT scratch at 0:B000.
.load_loop:
    mov ax, [D(curclus_buf)]
    cmp ax, 0FF8h
    jae .load_done
    sub ax, 2
    add ax, ax                ; * spt(2)
    add ax, 33                ; + firstdata
    mov [D(lba_buf)], ax
    mov bx, [D(loadoff_buf)]
    mov [D(bufoff_buf)], bx
    mov byte [D(sectcnt_buf)], 2
    mov ax, 1000h
    mov es, ax
    call read_sector
    xor ax, ax
    mov es, ax
    add word [D(loadoff_buf)], 1024

    ; next cluster: off = clus*3/2 ; read its FAT sector to 0x0B00.
    ; FAT12: the 12-bit value is the little-endian word at off =
    ; clus*3//2; even cluster takes the low 12 bits (word & 0xFFF),
    ; odd cluster the high 12 bits (word >> 4). Parity is the
    ; CLUSTER's, not the byte offset's.
    mov bx, [D(curclus_buf)]
    mov dl, bl                ; save low byte (parity + low value bits)
    mov al, 3                 ; ah=0 (xor ax,ax above; read_sector keeps it)
    mul bx                    ; ax = clus*3 (use the FULL cluster, not parity)
    shr ax, 1                 ; ax = off = clus*3//2
    mov si, ax                ; keep off in SI across the call (read_sector
                              ; preserves SI); push/pop would pop the ret addr
    mov cl, 9
    shr ax, cl                ; ax = off >> 9
    inc ax                    ; + reserved(1) -> FAT sector LBA
    mov [D(lba_buf)], ax
    mov word [D(bufoff_buf)], 0B000h
    mov byte [D(sectcnt_buf)], 1
    call read_sector
    and si, 01FFh
    add si, 0B000h
    ; FAT[off] = [es:si] (low byte), FAT[off+1] = [es:si+1] (high byte).
    ; value = word & 0xFFF (even) or (word >> 4) & 0xFFF (odd), where
    ; word = low | high<<8. Build ax = low | high<<8, then shift/mask.
    mov al, [es:si]
    mov ah, [es:si + 1]       ; ax = word (low | high<<8)
    test byte [D(curclus_buf)], 1
    jz .fat_even
    mov cl, 4
    shr ax, cl                ; odd: high 12 bits
.fat_even:
    and ax, 0FFFh
    mov [D(curclus_buf)], ax
    jmp .load_loop

.load_done:
    ; Chain complete; the EXE is staged at 0x1000:0 (linear 0x10000)
    ; and runs in place, leaving the IVT at 0:000-0:3FF intact.
    ; The staged bytes still carry the MZ header at the start of
    ; the chain: the header's load-module length (0x1c, little-endian)
    ; and header size in paragraphs (0x0a) tell where the load module
    ; begins, and the relocation table (offset 0x18, count 0x06)
    ; lists the segment words to adjust by the 0x1000 load base.
    ; Apply the relocations in place, then compact the load module
    ; down over the header so the entry point sits at 0x1000:0.
    ; The kernel startup (src/kernel_startup.asm) establishes
    ; DS=ES=SS=DGROUP and SP itself from the relocated segment
    ; words, so no segment constants are stamped here.
    ;
    ; BM flag at linear 0xF000 (ES=0x0F00, off 0), below the image, so
    ; it survives. The kernel reads it via far_copy_from_seg(0xF00,0).
    cli
    ; Set text mode 3 (80x25 colour) so the kernel's int 10h teletype has a
    ; valid text screen.
    mov ax, 0003h
    int 10h
    mov ax, 0F00h
    mov es, ax
    mov word [es:0], 0424Dh   ; BM flag at linear 0xF000
    mov ax, 1000h
    mov es, ax                ; ES:0 = staged EXE
    mov bx, [es:0x08]         ; header size in paragraphs
    mov [D(hdr_paras_buf)], bx
    mov cx, [es:0x06]         ; relocation count
    mov si, [es:0x18]         ; relocation table file offset
    jcxz .reloc_done
.reloc_loop:
    ; File offset of the word = header_bytes + seg*16 + off.
    mov ax, [es:si]
    mov dx, [es:si + 2]
    ; CX holds the live relocation count until LOOP below.
    times 4 shl dx, 1
    add ax, dx
    mov bx, [D(hdr_paras_buf)]
    times 4 shl bx, 1
    add ax, bx
    mov di, ax
    add word [es:di], 1000h   ; += load base
    add si, 4
    loop .reloc_loop
    .reloc_done:
    mov dx, [D(filesz_buf)]
    mov si, [D(hdr_paras_buf)]
    mov cl, 4
    shl si, cl                ; SI = header bytes (source)
    sub dx, si                ; DX = load-module length
    mov cx, dx
    mov ax, 1000h
    mov ds, ax
    mov es, ax
    xor di, di                ; destination = 0
    rep movsb
    jmp 1000h:0000            ; CS=0x1000, IP=0 -> kernel startup


disk_error:
    jmp $

; --- int 13h read sectors: lba_buf -> CHS, ES:bufoff_buf, sectcnt_buf ---
; Geometry hardcoded for the 1.44 MB image: spt=18, heads=2, total=36.
; One sector per call: a PC BIOS does not continue a read past the track end.
read_sector:
    ; LBA -> CHS for spt=18, heads=2 (total=36):
    ;   cyl = lba/36 ; rest = lba%36 ; head = rest/18 ; sector = rest%18 + 1.
    mov ax, [D(lba_buf)]
    mov dx, 0
    mov bx, 36
    div bx                    ; ax=cyl, dx=rest
    mov ch, al                ; CH = cylinder low
    mov al, dl
    mov bl, 18
    div bl                    ; al=head, ah=rest%18
    mov dh, al                ; DH = head
    mov al, ah
    inc al
    mov cl, al                ; CL = sector (1-based)
    mov ax, 0201h
    mov bx, [D(bufoff_buf)]   ; ES:BX destination
    xor dl, dl                ; drive 0 (A:)
    int 13h
    jc disk_error
    inc word [D(lba_buf)]
    add word [D(bufoff_buf)], 512
    dec byte [D(sectcnt_buf)]
    jnz read_sector
    ret

; --- engine data (block-relative via D()) ---
lba_buf:        dw 0
bufoff_buf:     dw 0
sectcnt_buf:    db 0
secnum_buf:     dw 0
curclus_buf:    dw 0
loadoff_buf:    dw 0
filesz_buf:     dw 0
hdr_paras_buf:  dw 0
target_name:    db "DOS125  "

engine_len equ $ - engine

times 510-($-$$) db 0
dw 0xAA55
