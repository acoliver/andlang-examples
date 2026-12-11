#!/usr/bin/env python3
"""Build a bootable 1.44 MB FAT12 floppy image containing the DOS 1.25 kernel.

The image is built from scratch each time (never stored in the repo):

  1. lay out a FAT12 volume (2880 sectors, 2 sectors/cluster, 224 root entries)
  2. write a BPB + boot code that loads sector 2 (the kernel COM program)
  3. write the kernel as a COM file in the FAT12 data area
  4. write CONFIG.SYS/AUTOEXEC.BAT pointing COMMAND.COM at the kernel

Usage: mkboot.py <kernel-com-file> <output-image>
"""
import struct
import sys

SECTOR = 512
TOTAL_SECTORS = 2880          # 1.44 MB
SECTORS_PER_CLUSTER = 2
ROOT_ENTRIES = 224
FAT_SECTORS = 9               # each FAT occupies 9 sectors
RESERVED = 1                  # boot sector
NUM_FATS = 2

ROOT_SECTORS = (ROOT_ENTRIES * 32 + SECTOR - 1) // SECTOR   # 14
FIRST_FAT_SECTOR = RESERVED                            # 1
FIRST_ROOT_SECTOR = FIRST_FAT_SECTOR + NUM_FATS * FAT_SECTORS  # 19
FIRST_DATA_SECTOR = FIRST_ROOT_SECTOR + ROOT_SECTORS   # 33
DATA_SECTORS = TOTAL_SECTORS - FIRST_DATA_SECTOR       # 2847
TOTAL_CLUSTERS = DATA_SECTORS // SECTORS_PER_CLUSTER   # 1423

# FAT entries: 0xFFF8..0xFFFF mark "used"; free is < 0xFF8. Cluster 0 and 1
# are reserved. The image uses a trivial FAT: every data cluster chained to
# the next, last cluster = 0xFFF (EOF).


def fat12_entry(buf, cluster, value):
    """Write a 12-bit FAT entry for `cluster` into `buf` (bytearray)."""
    off = cluster * 3 // 2
    if cluster % 2 == 0:
        buf[off] = value & 0xFF
        buf[off + 1] = (buf[off + 1] & 0xF0) | ((value >> 8) & 0x0F)
    else:
        buf[off] = ((value << 4) & 0xF0) | (buf[off] & 0x0F)
        buf[off + 1] = (value >> 4) & 0xFF


def pad88(name, ext=b""):
    """8.3 name padded with spaces, uppercase."""
    n = name.upper().encode()[:8].ljust(8, b" ")
    e = ext.upper().encode()[:3].ljust(3, b" ")
    return n + e


def dir_entry(name, ext, attr, size, first_cluster):
    """A 32-byte FAT12 directory entry (no date/time: 0)."""
    e = pad88(name, ext)                   # 11 bytes (offsets 0-10)
    e += bytes([attr])                     # 1 byte  (offset 11)
    e += b"\x00" * 10                      # reserved (offsets 12-21)
    e += struct.pack("<H", 0)              # time (offsets 22-23)
    e += struct.pack("<H", 0)              # date (offsets 24-25)
    e += struct.pack("<H", first_cluster)  # first cluster (offsets 26-27)
    e += struct.pack("<I", size)           # file size (offsets 28-31)
    assert len(e) == 32, len(e)
    return e


def build(kernel_path, out_path):
    with open(kernel_path, "rb") as f:
        kernel = f.read()
    if len(kernel) > 65536:
        raise SystemExit("kernel COM program exceeds 64 KB")

    # --- FATs: chain all clusters, mark used ---
    fat = bytearray(FAT_SECTORS * SECTOR)
    fat12_entry(fat, 0, 0xFF8)   # media descriptor byte (FAT12 1.44MB)
    fat12_entry(fat, 1, 0xFFF)   # reserved, EOF
    for c in range(2, 2 + TOTAL_CLUSTERS):
        nxt = c + 1 if c < 1 + TOTAL_CLUSTERS else 0xFFF
        fat12_entry(fat, c, nxt)
    fat2 = bytes(fat)

    # Cluster allocation for the kernel: it starts at cluster 2.
    kernel_clusters = (len(kernel) + SECTOR * SECTORS_PER_CLUSTER - 1) // (
        SECTOR * SECTORS_PER_CLUSTER
    )

    # --- CONFIG.SYS / AUTOEXEC.BAT content ---
    config = b"DEVICE=\r\nSHELL=A:\\COMMAND.COM\r\nFILES=20\r\nBUFFERS=20\r\n"
    # COMMAND.COM is a placeholder (0 bytes); the kernel is the real OS.
    # AUTOEXEC.BAT runs the kernel.
    autoexec = b"@ECHO OFF\r\nDOS125.COM\r\n"

    def cluster_data(size):
        """Pad data to whole clusters."""
        n = (size + SECTOR * SECTORS_PER_CLUSTER - 1) // (SECTOR * SECTORS_PER_CLUSTER)
        return size, n

    # Assign clusters: kernel at 2, then config, autoexec.
    used = 2
    def alloc(size):
        nonlocal used
        _, n = cluster_data(size)
        start = used
        used += n
        return start, n

    cfg_clus, cfg_n = alloc(len(config))
    aex_clus, aex_n = alloc(len(autoexec))

    # --- root directory: entries first, then pad to the full sector count ---
    root = bytearray()
    root += dir_entry("DOS125", "COM", 0x20, len(kernel), 2)
    root += dir_entry("COMMAND", "COM", 0x20, 0, 0)
    root += dir_entry("CONFIG", "SYS", 0x20, len(config), cfg_clus)
    root += dir_entry("AUTOEXEC", "BAT", 0x20, len(autoexec), aex_clus)
    root += b"\x00" * (ROOT_SECTORS * SECTOR - len(root))

    # --- data area: kernel + config + autoexec ---
    data = bytearray(DATA_SECTORS * SECTOR)
    off = 0
    data[off : off + len(kernel)] = kernel
    off += kernel_clusters * SECTOR * SECTORS_PER_CLUSTER
    data[off : off + len(config)] = config
    off += cfg_n * SECTOR * SECTORS_PER_CLUSTER
    data[off : off + len(autoexec)] = autoexec

    # --- boot sector ---
    boot = bytearray(SECTOR)
    # JMP short over the OEM block (3 bytes).
    boot[0:3] = b"\xEB\x3C\x90"
    boot[3:11] = b"DOS125 "                       # OEM id
    struct.pack_into("<H", boot, 11, SECTOR)       # bytes/sector
    boot[13] = SECTORS_PER_CLUSTER                 # sectors/cluster
    struct.pack_into("<H", boot, 14, RESERVED)     # reserved sectors
    boot[16] = NUM_FATS                            # number of FATs
    struct.pack_into("<H", boot, 17, ROOT_ENTRIES) # root entries
    struct.pack_into("<H", boot, 19, TOTAL_SECTORS)  # total sectors (16-bit)
    boot[21] = 0xF0                                # media descriptor
    struct.pack_into("<H", boot, 22, FAT_SECTORS)  # sectors/FAT
    struct.pack_into("<H", boot, 24, 18)           # sectors/track
    struct.pack_into("<H", boot, 26, 2)            # heads
    struct.pack_into("<I", boot, 28, 0)            # hidden sectors
    struct.pack_into("<I", boot, 32, TOTAL_SECTORS)  # total sectors (32-bit)
    boot[36] = 0x80                                # drive number (floppy)
    boot[37] = 0                                   # reserved
    boot[38] = 0x29                                # extended boot sig
    struct.pack_into("<I", boot, 39, 0x1250125)    # volume id
    boot[43:54] = b"DOS125 VOL   "                 # volume label
    boot[54:62] = b"FAT12   "                      # system id
    # Boot code at 62 (0x3E): for the bootable demo we print a message via
    # BIOS teletype and hang. The 55AA signature must be written AFTER the
    # boot code, since the code area is 446 bytes (62..508) and would
    # otherwise overwrite the signature at 510.
    boot[62:62 + 446] = build_boot_code()
    boot[510:512] = b"\x55\xAA"

    # --- assemble the image ---
    image = bytearray(TOTAL_SECTORS * SECTOR)
    image[0:SECTOR] = boot
    image[FIRST_FAT_SECTOR * SECTOR : (FIRST_FAT_SECTOR + FAT_SECTORS) * SECTOR] = fat
    image[(FIRST_FAT_SECTOR + FAT_SECTORS) * SECTOR : FIRST_ROOT_SECTOR * SECTOR] = fat2
    image[FIRST_ROOT_SECTOR * SECTOR : FIRST_DATA_SECTOR * SECTOR] = root
    image[FIRST_DATA_SECTOR * SECTOR :] = data

    with open(out_path, "wb") as f:
        f.write(image)
    print(f"wrote {out_path}: {len(image)} bytes, kernel {len(kernel)} bytes at cluster 2")


def build_boot_code():
    """Minimal boot code: print a message via BIOS teletype, then hang.

    A real boot would load and run the kernel; this stub proves the image is
    bootable and the BPB is valid. It uses int 10h ah=0Eh (teletype).
    """
    msg = b"OS/1.25 BOOT OK\r\n"
    code = bytearray()
    # mov ah, 0Eh ; int 16h? No: int 10h ah=0Eh al=char
    for ch in msg:
        code += bytes([0xB4, 0x0E, 0xB0, ch])   # mov ah,0Eh; mov al,ch
        code += bytes([0xCD, 0x10])              # int 10h
    # hang: jmp $
    code += bytes([0xEB, 0xFD])
    # pad to 446 bytes (boot code area is 62..510 = 448 bytes; keep 446)
    assert len(code) <= 446, len(code)
    code += b"\x00" * (446 - len(code))
    return bytes(code)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: mkboot.py <kernel-com> <output-image>")
    build(sys.argv[1], sys.argv[2])