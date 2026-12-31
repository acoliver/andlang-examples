#!/bin/bash
# Inject the fragmented FRAG.COM fixture into a temporary copy of the DOS
# 1.25 boot image. Runs inside the qemutest container (nasm + dd available).
# Usage: inject-loader.sh <source-image> <dest-image>
#
# Layout of the shipped image (verified against FAT1/root directory):
#   kernel chain 2..49, CONFIG.SYS at 50, AUTOEXEC.BAT at 52,
#   HELLO.COM at 54. Clusters 80, 82 and 85 are free on the shipped
#   image and are used here as a deliberately fragmented chain:
#   80 -> 85 -> 82 (EOC). The chain skips the free cluster 60 and the
#   non-adjacent cluster 82, so a loader that assumes sequential
#   clusters (or that reads only the first cluster) cannot reach the
#   code, which lives in the last 11 bytes of the third cluster.
#   Data sector for cluster c is 33 + (c-2)*2.
#
# The source image is opened read-only by the caller and never modified;
# all writes go to the destination copy.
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

for c in 80 82 85; do
    v=$(fat_value "$c")
    if [[ $v -ne 0 ]]; then
        echo "inject-loader: cluster $c not free (FAT entry $v)" >&2
        exit 1
    fi
done

opts=()
if [[ ${TEST_RDBLK:-0} == 1 ]]; then opts+=(-DTEST_RDBLK); fi
if [[ ${TEST_ARGS:-0} == 1 ]]; then opts+=(-DTEST_ARGS); fi
nasm "${opts[@]}" -f bin -o /tmp/FRAG.COM "$testdir/frag.asm"
size=$(wc -c < /tmp/FRAG.COM)
if [[ $size -ne 3071 ]]; then
    echo "inject-loader: FRAG.COM is $size bytes, expected 3071" >&2
    exit 1
fi

# Write one 12-bit FAT entry into FAT1 at offset 512 + n*3/2, preserving
# the shared nibble of the neighbouring entry (same even/odd packing as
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

# Fragmented chain: 80 -> 85 -> 82 (EOC). Write to FAT1 (offset 512) and
# mirror into FAT2 (sector 10, offset 5120).
for base in 512 5120; do
    fat_set 80 85 "$base"
    fat_set 85 82 "$base"
    fat_set 82 0xFFF "$base"
done

# Data: cluster 80 at sector 189, cluster 85 at sector 199, cluster 82
# at sector 193. Each cluster holds one 1024-byte chunk of the file,
# in file order, and only the first 3071 bytes are written.
dd if=/tmp/FRAG.COM ibs=1024 skip=0 count=1 of="$dst" obs=512 seek=189 conv=notrunc status=none
dd if=/tmp/FRAG.COM ibs=1024 skip=1 count=1 of="$dst" obs=512 seek=199 conv=notrunc status=none
dd if=/tmp/FRAG.COM ibs=1024 skip=2 count=1 of="$dst" obs=512 seek=193 conv=notrunc status=none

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
# first free slot is 5 (offset 160). FRAG.COM starts at cluster 80.
make_entry FRAG COM "$size" 80 | dd of="$dst" bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none

echo "injected FRAG.COM ($size bytes, chain 80 -> 85 -> 82) into $dst"
