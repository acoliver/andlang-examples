; Generate an empty FAT12 data disk. All geometry comes from -D options:
; SPT, HEADS, TOTAL, SPC, FATSIZ, ROOT, MEDIA.
        bits 16
        db 0xEB, 0x3C, 0x90
        db 'BLANKFAT'
        dw 512
        db SPC
        dw 1
        db 2
        dw ROOT
        dw TOTAL
        db MEDIA
        dw FATSIZ
        dw SPT
        dw HEADS
        times 510-($-$$) db 0
        dw 0xAA55
%rep 2
        db MEDIA, 0xFF, 0xFF
        times FATSIZ*512-3 db 0
%endrep
        times TOTAL*512-($-$$) db 0
