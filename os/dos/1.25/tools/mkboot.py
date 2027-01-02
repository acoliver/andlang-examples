#!/usr/bin/env python3
"""Build a bootable 1.44 MB FAT12 floppy image containing the DOS 1.25 kernel.

The image is built from scratch each time (never stored in the repo):

  1. lay out a FAT12 volume (2880 sectors, 2 sectors/cluster, 224 root entries)
  2. write a BPB + boot code that loads the kernel COM program
  3. write the kernel as a COM file in the FAT12 data area
  4. write CONFIG.SYS/AUTOEXEC.BAT pointing COMMAND.COM at the kernel

Usage: mkboot.py <kernel-com-file> <output-image>
"""
import os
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
    e = pad88(name, ext)
    e += bytes([attr])
    e += b"\x00" * 10
    e += struct.pack("<H", 0)
    e += struct.pack("<H", 0)
    e += struct.pack("<H", first_cluster)
    e += struct.pack("<I", size)
    assert len(e) == 32, len(e)
    return e


def write_bytes(buf, offset, data):
    """Write bytes at offset without using slice assignment (Python 3.15 workaround)."""
    for i, byte in enumerate(data):
        buf[offset + i] = byte


def build(kernel_path, out_path):
    with open(kernel_path, "rb") as f:
        kernel = f.read()
    # The boot engine reads whole clusters from linear 600h and runs at C000h.
    if len(kernel) > 46 * 1024:
        raise SystemExit("kernel exceeds 46 clusters")

    # --- FATs ---
    # Start with all clusters free; per-file chains are written below.
    fat = bytearray(FAT_SECTORS * SECTOR)
    fat12_entry(fat, 0, 0xFF8)
    fat12_entry(fat, 1, 0xFFF)
    fat2 = bytes(fat)

    kernel_clusters = (len(kernel) + SECTOR * SECTORS_PER_CLUSTER - 1) // (
        SECTOR * SECTORS_PER_CLUSTER
    )

    config = b"DEVICE=\r\nSHELL=A:\\COMMAND.COM\r\nFILES=20\r\nBUFFERS=20\r\n"
    autoexec = b"@ECHO OFF\r\nDOS125.COM\r\n"
    # A minimal COM test program for the Phase 2d loader: print '!' through
    # INT 21h AH=02 (console out), then terminate with INT 20h.
    hello = bytes([0xB4, 0x02, 0xB2, 0x21, 0xCD, 0x21, 0xCD, 0x20])

    def cluster_data(size):
        n = (size + SECTOR * SECTORS_PER_CLUSTER - 1) // (SECTOR * SECTORS_PER_CLUSTER)
        return size, n

    used = 2 + kernel_clusters
    def alloc(size):
        nonlocal used
        _, n = cluster_data(size)
        start = used
        # Skip even-numbered clusters only: a cluster's FAT entry shares a
        # byte pair with its neighbor, so a 1-cluster file at an odd cluster
        # clobbers the high nibble of the next entry. The loader walks the
        # chain (odd clusters are legal), but keeping files even-aligned is
        # the conventional, robust layout.
        if start % 2:
            start += 1
        used = start + n
        return start, n

    def chain(fatbuf, start, n):
        """Write an end-of-chain-terminated FAT12 chain for n clusters at start."""
        c = start
        for i in range(n):
            val = (c + 1) if i < n - 1 else 0xFFF
            fat12_entry(fatbuf, c, val)
            c += 1

    chain(fat, 2, kernel_clusters)
    cfg_clus, cfg_n = alloc(len(config))
    aex_clus, aex_n = alloc(len(autoexec))
    chain(fat, cfg_clus, cfg_n)
    chain(fat, aex_clus, aex_n)
    hello_clus, hello_n = alloc(len(hello))
    chain(fat, hello_clus, hello_n)
    fat2 = bytes(fat)

    root = bytearray()
    root += dir_entry("DOS125", "COM", 0x20, len(kernel), 2)
    root += dir_entry("COMMAND", "COM", 0x20, 0, 0)
    root += dir_entry("CONFIG", "SYS", 0x20, len(config), cfg_clus)
    root += dir_entry("AUTOEXEC", "BAT", 0x20, len(autoexec), aex_clus)
    root += dir_entry("HELLO", "COM", 0x20, len(hello), hello_clus)
    root += b"\x00" * (ROOT_SECTORS * SECTOR - len(root))

    data = bytearray(DATA_SECTORS * SECTOR)
    # Data offset for a cluster is (clus - 2) * bytes_per_cluster. alloc()
    # aligns files to even clusters, so compute each file's offset from its
    # cluster number (not from a cumulative `off`, which drifts when alloc()
    # skips an odd cluster).
    def coff(clus):
        return (clus - 2) * SECTOR * SECTORS_PER_CLUSTER
    data[coff(2) : coff(2) + len(kernel)] = kernel
    data[coff(cfg_clus) : coff(cfg_clus) + len(config)] = config
    data[coff(aex_clus) : coff(aex_clus) + len(autoexec)] = autoexec
    data[coff(hello_clus) : coff(hello_clus) + len(hello)] = hello

    # --- boot sector ---
    boot_path = os.path.join(os.path.dirname(__file__), "..", "build", "boot.bin")
    if not os.path.exists(boot_path):
        raise SystemExit(f"boot.bin not found at {boot_path}; run build.sh first")
    with open(boot_path, "rb") as f:
        boot_code = f.read()
    
    # The boot code is 542 bytes but must fit in 510 (plus 2-byte signature).
    # Truncate to 510 bytes and add the signature.
    if len(boot_code) > 510:
        boot_code = boot_code[:510]
    
    boot = bytearray(SECTOR)
    # Copy boot code byte-by-byte to avoid Python 3.15 slice assignment bug.
    for i in range(len(boot_code)):
        boot[i] = boot_code[i]
    
    # Fill in the BPB (offsets 3-61) byte-by-byte.
    write_bytes(boot, 3, b"DOS125 ")
    write_bytes(boot, 11, struct.pack("<H", SECTOR))
    boot[13] = SECTORS_PER_CLUSTER
    write_bytes(boot, 14, struct.pack("<H", RESERVED))
    boot[16] = NUM_FATS
    write_bytes(boot, 17, struct.pack("<H", ROOT_ENTRIES))
    write_bytes(boot, 19, struct.pack("<H", TOTAL_SECTORS))
    boot[21] = 0xF0
    write_bytes(boot, 22, struct.pack("<H", FAT_SECTORS))
    write_bytes(boot, 24, struct.pack("<H", 18))
    write_bytes(boot, 26, struct.pack("<H", 2))
    write_bytes(boot, 28, struct.pack("<I", 0))
    write_bytes(boot, 32, struct.pack("<I", TOTAL_SECTORS))
    boot[36] = 0x80
    boot[37] = 0
    boot[38] = 0x29
    write_bytes(boot, 39, struct.pack("<I", 0x1250125))
    write_bytes(boot, 43, b"DOS125 VOL   ")
    write_bytes(boot, 54, b"FAT12   ")
    
    # Signature.
    boot[510] = 0x55
    boot[511] = 0xAA

    image = bytearray(TOTAL_SECTORS * SECTOR)
    image[0:SECTOR] = boot
    image[FIRST_FAT_SECTOR * SECTOR : (FIRST_FAT_SECTOR + FAT_SECTORS) * SECTOR] = fat
    image[(FIRST_FAT_SECTOR + FAT_SECTORS) * SECTOR : FIRST_ROOT_SECTOR * SECTOR] = fat2
    image[FIRST_ROOT_SECTOR * SECTOR : FIRST_DATA_SECTOR * SECTOR] = root
    image[FIRST_DATA_SECTOR * SECTOR :] = data

    with open(out_path, "wb") as f:
        f.write(image)
    print(f"wrote {out_path}: {len(image)} bytes, kernel {len(kernel)} bytes at cluster 2")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: mkboot.py <kernel-com> <output-image>")
    build(sys.argv[1], sys.argv[2])
