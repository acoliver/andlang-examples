#!/bin/bash
# Inject the BNDRY.COM / BND.DAT / BND2.DAT fixtures into a temporary copy
# of the DOS 1.25 boot image. Runs inside the qemutest container (nasm + dd
# available). Usage: inject-boundary.sh <source-image> <dest-image>
#
# Layout of the shipped image (verified against FAT1/root directory):
#   the kernel chain, then CONFIG.SYS, AUTOEXEC.BAT and HELLO.COM.
#   Clusters 80..90 are free and are used here: BNDRY.COM as the chain
#   80..84 -> 88 -> 89 -> 90 (eight clusters, at most 8192 bytes), BND.DAT
#   as the two-cluster chain 85 -> 87, BND2.DAT at 86. Data sector for
#   cluster c is 33 + (c-2)*2.
#
# BND.DAT is pre-created as 2048 bytes of 0xCC so the boundary fixture
# can write records at the start (RR=0) and beyond EOF (RR=40, byte
# 5120) without depending on the kernel's create path. BND2.DAT is a
# second 1024-byte 0xCC file kept separate so the gap test cannot
# destroy another test's fixture. The fixture writes to these files
# only through the INT 21h FCB services under test, and the source
# image is opened read-only by the caller.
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

for c in 80 81 82 83 84 85 86 87 88 89 90; do
    v=$(fat_value "$c")
    if [[ $v -ne 0 ]]; then
        echo "inject-boundary: cluster $c not free (FAT entry $v)" >&2
        exit 1
    fi
done

nasm -f bin -o /tmp/BNDRY.COM "$testdir/boundary.asm"
size=$(wc -c < /tmp/BNDRY.COM)

# Write one 12-bit FAT entry into FAT1/FAT2 at base, preserving the
# shared nibble of the neighbouring entry (same even/odd packing as
# fat_value above). value 0xFFF is end-of-chain.
fat_set() {
    local n=$1 value=$2 base=$3
    local off=$((base + n * 3 / 2))
    local b0 b1
    if (( n % 2 == 0 )); then
        b1=$(dd if="$dst" bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
        printf "$(printf '\\x%02x' $((value & 0xFF)))" | dd of="$dst" bs=1 seek="$off" conv=notrunc status=none
        printf "$(printf '\\x%02x' $(((b1 & 0xF0) | ((value >> 8) & 0x0F))))" | dd of="$dst" bs=1 seek=$((off + 1)) conv=notrunc status=none
    else
        b0=$(dd if="$dst" bs=1 skip="$off" count=1 status=none | od -An -tu1 | tr -d ' ')
        printf "$(printf '\\x%02x' $((((value << 4) & 0xF0) | (b0 & 0x0F))))" | dd of="$dst" bs=1 seek="$off" conv=notrunc status=none
        printf "$(printf '\\x%02x' $((value >> 4)))" | dd of="$dst" bs=1 seek=$((off + 1)) conv=notrunc status=none
    fi
}

# BNDRY.COM chain 80 -> 84 -> 88 -> 89 -> 90 (EOC), BND.DAT
# chain 85 -> 87 (EOC), BND2.DAT 86 -> EOC.
for base in 512 5120; do
    fat_set 80 81 "$base"
    fat_set 81 82 "$base"
    fat_set 82 83 "$base"
    fat_set 83 84 "$base"
    fat_set 84 88 "$base"
    fat_set 88 89 "$base"
    fat_set 89 90 "$base"
    fat_set 90 0xFFF "$base"
    fat_set 85 87 "$base"
    fat_set 86 0xFFF "$base"
    fat_set 87 0xFFF "$base"
done

# Data: BNDRY.COM spans clusters 80..84 (sectors 189..198) and 88..90
# (sectors 205..210); BND.DAT uses clusters 85 (sector 199) and 87
# (sector 203); BND2.DAT uses cluster 86 (sector 201).
[[ $size -le 8192 ]] || { echo "inject-boundary: BNDRY.COM too large ($size bytes)" >&2; exit 1; }
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=189 count=2 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=191 skip=2 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=193 skip=4 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=195 skip=6 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=197 skip=8 count=2 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=205 skip=10 count=2 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=207 skip=12 conv=notrunc status=none
dd if=/tmp/BNDRY.COM of="$dst" bs=512 seek=209 skip=14 count=2 conv=notrunc status=none
printf '\xcc%.0s' $(seq 1 1024) | dd of="$dst" bs=512 seek=199 conv=notrunc status=none
printf '\xcc%.0s' $(seq 1 1024) | dd of="$dst" bs=512 seek=203 conv=notrunc status=none
printf '\xcc%.0s' $(seq 1 1024) | dd of="$dst" bs=512 seek=201 conv=notrunc status=none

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

# Root directory is sector 19. HELLO.COM is slot 4 (offset 128);
# append the fixtures in slots 5, 6 and 7 (offsets 160, 192, 224).
make_entry BNDRY COM "$size" 80 | dd of="$dst" bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none
make_entry BND DAT 2048 85 | dd of="$dst" bs=1 seek=$((19 * 512 + 192)) conv=notrunc status=none
make_entry BND2 DAT 1024 86 | dd of="$dst" bs=1 seek=$((19 * 512 + 224)) conv=notrunc status=none

echo "injected BNDRY.COM ($size bytes @ cluster 80..84 -> 88 -> 89 -> 90), BND.DAT (2048 bytes @ cluster 85 -> 87) and BND2.DAT (1024 bytes @ cluster 86) into $dst"
