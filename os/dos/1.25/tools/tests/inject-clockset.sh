#!/bin/bash
# Inject the CLOCKSET.COM fixture into a temporary copy of the DOS 1.25
# boot image. Runs inside the qemutest container (nasm + dd available).
# Usage: inject-clockset.sh <source-image> <dest-image>
#
# Layout of the shipped image (verified against FAT1/root directory):
#   kernel chain 2..49, CONFIG.SYS at 50, AUTOEXEC.BAT at 52,
#   HELLO.COM at 54. Cluster 80 is the first free even cluster and is
#   used here. Data sector for cluster c is 33 + (c-2)*2.
#
# The source image is opened read-only by the caller and never modified;
# all writes go to the destination copy.
set -eu

src=$1
dst=$2
testdir=$(dirname "$0")

cp "$src" "$dst"

# Read a FAT12 entry from FAT1 (sector 1, file offset 512) and print its
# 12-bit value in decimal. Even clusters: b0 | ((b1 & 0x0F) << 8).
fat_value() {
    local n=$1
    local off=$((512 + n * 3 / 2))
    local b0 b1
    b0=$(dd if="$dst" bs=1 skip="$off" count=1 status=none | od -An -tu1 | tr -d ' ')
    b1=$(dd if="$dst" bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
    echo $(( b0 | ((b1 & 0x0F) << 8) ))
}

v=$(fat_value 80)
if [[ $v -ne 0 ]]; then
    echo "inject-clockset: cluster 80 not free (FAT entry $v)" >&2
    exit 1
fi

nasm -f bin -o /tmp/CLOCKSET.COM "$testdir/clockset.asm"
size=$(wc -c < /tmp/CLOCKSET.COM | tr -d ' ')
if [[ $size -gt 1024 ]]; then
    echo "inject-clockset: CLOCKSET.COM is $size bytes, exceeds one cluster" >&2
    exit 1
fi

# FAT entry: cluster 80 -> EOC. Both FAT1 (offset 512) and FAT2
# (sector 10, offset 5120) get the low byte 0xFF and the low nibble
# 0x0F of the next byte; the next byte's high nibble belongs to the
# odd neighbour, which is 0 here and stays 0.
fat_set() {
    local n=$1 value=$2 base=$3
    local off=$((base + n * 3 / 2))
    local b1
    b1=$(dd if="$dst" bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
    printf "$(printf '\\x%02x' $((value & 0xFF)))" | dd of="$dst" bs=1 seek="$off" conv=notrunc status=none
    printf "$(printf '\\x%02x' $(((b1 & 0xF0) | ((value >> 8) & 0x0F))))" | dd of="$dst" bs=1 seek=$((off + 1)) conv=notrunc status=none
}

# Cluster 80 -> EOC, in FAT1 (offset 512) and FAT2 (offset 5120).
fat_set 80 0xFFF 512
fat_set 80 0xFFF 5120

# Data: cluster 80 at sector 189.
dd if=/tmp/CLOCKSET.COM of="$dst" bs=512 seek=189 conv=notrunc status=none

# 32-byte directory entry: name(8) ext(3) attr(1) + 10 zero bytes
# (reserved/nt/ctime/cdate) + access date(2) + first cluster(2) + size(4).
make_entry() {
    local name=$1 ext=$2 size=$3 clus=$4
    printf '%-8s%-3s\x20' "$name" "$ext"
    printf '\0%.0s' {1..10}
    printf '\0\0\0\0'
    printf "$(printf '\\x%02x\\x%02x' $((clus & 0xFF)) $(( (clus >> 8) & 0xFF )))"
    printf "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x' $((size & 0xFF)) $(( (size >> 8) & 0xFF )) $(( (size >> 16) & 0xFF )) $(( (size >> 24) & 0xFF )))"
}

# Root directory is sector 19. HELLO.COM is slot 4 (offset 128); the
# first free slot is 5 (offset 160). CLOCKSET.COM starts at cluster 80.
make_entry CLOCKSET COM "$size" 80 | dd of="$dst" bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none

echo "injected CLOCKSET.COM ($size bytes @ cluster 80) into $dst"
