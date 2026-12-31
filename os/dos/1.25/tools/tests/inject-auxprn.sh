#!/bin/bash
# Inject the AUXPRN.COM fixture into a temporary copy of the DOS 1.25
# boot image. Runs inside the qemutest container (nasm + dd available).
# Usage: inject-auxprn.sh <source-image> <dest-image>
#
# Same layout as inject.sh: kernel chain 2..49, CONFIG.SYS at 50,
# AUTOEXEC.BAT at 52, HELLO.COM at 54. Cluster 80 is the first free
# even cluster; data sector for cluster c is 33 + (c-2)*2, so cluster
# 80 is sector 189. Root directory is sector 19; HELLO.COM is slot 4
# (offset 128), so AUXPRN goes in slot 5 (offset 160).
set -eu

src=$1
dst=$2
testdir=$(dirname "$0")

cp "$src" "$dst"

# Read a FAT12 entry from FAT1 (sector 1, file offset 512) and print its
# 12-bit value in decimal. Even clusters: b0 | ((b1 & 0x0F) << 8);
# odd clusters: (b1 >> 4) | (b2 << 4) -- decode via the 16-bit word.
fat_value() {
    local n=$1
    local off=$((512 + n * 3 / 2))
    local b0 b1 b2
    b0=$(dd if="$dst" bs=1 skip="$off" count=1 status=none | od -An -tu1 | tr -d ' ')
    b1=$(dd if="$dst" bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
    b2=$(dd if="$dst" bs=1 skip=$((off + 2)) count=1 status=none | od -An -tu1 | tr -d ' ')
    if (( n % 2 == 0 )); then
        echo $(( b0 | ((b1 & 0x0F) << 8) ))
    else
        echo $(( (b1 >> 4) | (b2 << 4) ))
    fi
}

v=$(fat_value 80)
if [[ $v -ne 0 ]]; then
    echo "inject-auxprn: cluster 80 not free (FAT entry $v)" >&2
    exit 1
fi

nasm -f bin -o /tmp/AUXPRN.COM "$testdir/auxprn.asm"
size=$(wc -c < /tmp/AUXPRN.COM)

# FAT entry: cluster 80 -> EOC. Even, so the entry is the low byte
# plus the low nibble of the next byte: write 0xFF then 0x0F (the
# next byte's high nibble belongs to the odd neighbour, which is 0
# here and stays 0).
printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((512 + 120)) conv=notrunc status=none
# Mirror into FAT2 (sector 10).
printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((5120 + 120)) conv=notrunc status=none

# Data: cluster 80 at sector 189.
dd if=/tmp/AUXPRN.COM of="$dst" bs=512 seek=189 conv=notrunc status=none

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

# Slot 5 (offset 160).
make_entry AUXPRN COM "$size" 80 | dd of="$dst" bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none

echo "injected AUXPRN.COM ($size bytes @ cluster 80) into $dst"
