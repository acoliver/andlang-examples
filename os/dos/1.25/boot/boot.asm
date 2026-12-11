; DOS 1.25 boot sector for FAT12 floppy
; Loads DOS125.COM from the root directory and jumps to it
;
; Complete 512-byte boot sector:
;   - Bytes 0-2:   jmp short over the BPB
;   - Bytes 3-61:  BPB (filled by mkboot.py)
;   - Bytes 62-509: boot code
;   - Bytes 510-511: 0xAA55 signature
;
; Assembled with: nasm -f bin -o boot.bin boot.asm

org 7C00h
bits 16

; Jump over the BPB
    db 0xEB, 0x3C, 0x90

; BPB area (offsets 3-61, filled by mkboot.py)
    times 59 db 0

; BPB offsets
spc           equ 13
reserved      equ 14
nfat          equ 16
rootent       equ 17
sectfat       equ 22
spt           equ 24
heads         equ 26

; Boot code at offset 62
start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 7C00h
    sti
    mov [bootdrv], dl

    ; rootsec = (rootent * 32 + 511) >> 9
    mov ax, [rootent]
    mov bx, 32
    mul bx
    add ax, 511
    mov cl, 9
    shr ax, cl
    mov [rootsec_buf], ax

    ; firrec = reserved + nfat * sectfat
    mov ax, [reserved]
    mov al, [nfat]
    mov bl, [sectfat]
    mul bl
    add ax, [reserved]
    mov [firrec_buf], ax

    ; firstdata = firrec + rootsec
    mov ax, [firrec_buf]
    add ax, [rootsec_buf]
    mov [firstdata_buf], ax

    ; Search root for DOS125.COM
    mov word [secnum_buf], 0
.search_sector:
    mov ax, [firrec_buf]
    add ax, [secnum_buf]
    mov [lba_buf], ax
    mov word [bufseg_buf], 0x0500
    mov word [bufoff_buf], 0
    mov byte [sectcnt_buf], 1
    call read_sector
    mov si, 0x0500
    mov cx, 16
.search_entry:
    mov al, [si]
    test al, al
    jz .next_entry
    cmp al, 0E5h
    je .next_entry
    mov di, target_name
    mov cx, 11
    repe cmpsb
    je .found_file
.next_entry:
    add si, 32
    loop .search_entry
    inc word [secnum_buf]
    mov ax, [secnum_buf]
    cmp ax, [rootsec_buf]
    jb .search_sector
    jmp disk_error

.found_file:
    mov ax, [si+26]
    mov [curclus_buf], ax      ; curclus = first cluster from directory
    mov word [loadoff_buf], 0x0100

.load_cluster:
    mov ax, [curclus_buf]
    cmp ax, 0xFF8
    jae .load_done

    ; FAT offset = clus * 3 / 2
    mov ax, [curclus_buf]
    mov bx, 3
    mul bx
    mov bx, 2
    div bx
    mov [fatoff_buf], ax

    ; Read FAT sector
    mov ax, [fatoff_buf]
    mov cl, 9
    shr ax, cl
    add ax, [reserved]
    mov [lba_buf], ax
    mov word [bufseg_buf], 0x0600
    mov word [bufoff_buf], 0
    mov byte [sectcnt_buf], 1
    call read_sector

    ; Extract 12-bit FAT entry
    mov ax, [fatoff_buf]
    test al, 1
    jz .fat_even
    ; odd cluster
    mov bx, 0x0600
    mov si, [fatoff_buf]
    mov al, [bx+si]
    mov ah, [bx+si+1]
    mov cl, 4
    shr ax, cl
    and ax, 0xFFF
    jmp .fat_done
.fat_even:
    mov bx, 0x0600
    mov si, [fatoff_buf]
    mov al, [bx+si]
    mov ah, [bx+si+1]
    and ax, 0xFFF
.fat_done:
    ; AX now has the next cluster; save it for the next iteration
    mov [nextclus_buf], ax

    ; data sector = firstdata + (curclus - 2) * spc
    mov ax, [curclus_buf]
    sub ax, 2
    mov bx, ax
    mov al, [spc]
    mov ah, 0
    mul bx
    add ax, [firstdata_buf]
    mov [lba_buf], ax

    ; Read spc sectors
    mov word [bufseg_buf], 0
    mov ax, [loadoff_buf]
    mov [bufoff_buf], ax
    mov al, [spc]
    mov [sectcnt_buf], al
    call read_sector

    ; Advance: curclus = nextclus, loadoff += spc * 512
    mov ax, [nextclus_buf]
    mov [curclus_buf], ax
    mov ax, [spc]
    mov cl, 9
    shl ax, cl
    add [loadoff_buf], ax
    jmp .load_cluster

.load_done:
    ; Jump to the loaded program
    mov ax, 0
    mov ss, ax
    mov sp, 0xFFFE
    jmp 0:0x0100

; Read sector: LBA -> CHS, int 13h ah=2
read_sector:
    pusha
    mov ax, [heads]
    mov bl, [spt]
    mov bh, 0
    mul bx
    mov bx, ax
    mov ax, [lba_buf]
    xor dx, dx
    div bx
    mov [cyl_buf], ax
    mov ax, dx
    mov bl, [spt]
    mov bh, 0
    xor dx, dx
    div bx
    mov [head_buf], ax
    inc dx
    mov [sec_buf], dx
    popa
    mov ah, 2
    mov al, [sectcnt_buf]
    mov dl, [bootdrv]
    mov dh, [head_buf]
    mov ch, [cyl_buf]
    mov cl, [sec_buf]
    mov ax, [bufseg_buf]
    mov es, ax
    mov bx, [bufoff_buf]
    int 13h
    jc disk_error
    cmp al, [sectcnt_buf]
    jne disk_error
    ret

disk_error:
    jmp $

target_name: db "DOS125  COM"

; Working variables
bootdrv:      db 0
cyl_buf:      dw 0
head_buf:     dw 0
sec_buf:      dw 0
lba_buf:      dw 0
bufseg_buf:   dw 0
bufoff_buf:   dw 0
sectcnt_buf:  db 0
rootsec_buf:  dw 0
firrec_buf:   dw 0
firstdata_buf: dw 0
secnum_buf:   dw 0
curclus_buf:  dw 0
nextclus_buf: dw 0
loadoff_buf:  dw 0
fatoff_buf:   dw 0
