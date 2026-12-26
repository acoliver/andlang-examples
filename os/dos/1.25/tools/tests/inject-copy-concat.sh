#!/bin/bash
# Inject the COPY concatenation /A /B fixtures into a temporary
# copy of the DOS 1.25 boot image. Runs inside the qemutest
# container (dd available). Usage:
#   inject-copy-concat.sh <source-image> <dest-image>
#
# Layout of the shipped image (verified against FAT1/root
# directory): kernel chain 2..49, CONFIG.SYS at 50, AUTOEXEC.BAT
# at 52, HELLO.COM at 54. Clusters 84, 86, 88, 90, 92, 94, 96,
# 98 are the next free even clusters and are used here. Data
# sector for cluster c is 33 + (c-2)*2.
#
# Fixtures:
#   ONE.TXT    3 bytes "ONE"                        cluster 84
#   TWO.TXT    3 bytes "TWO"                        cluster 86
#   THREE.TXT  5 bytes "THREE"                      cluster 88
#   ZED.TXT    7 bytes "AB\x1aCD" (Ctrl-Z mid-file) cluster 90
#   PRE.TXT    2 bytes "P!"                         cluster 92
#   BIN.TXT    5 bytes "B\x1aXYZ" (Ctrl-Z at byte 1) cluster 94
#   ZED2.TXT   4 bytes "Q\x1aRS" (Ctrl-Z at byte 1) cluster 96
#   EMPTY.TXT  0 bytes                              cluster 98
#
# The zero-length EMPTY.TXT uses cluster 98 but its size is 0;
# the cluster is still marked end-of-chain so the directory
# entry is well formed. The shipped image is opened read-only
# by the caller and never modified; all writes go to the
# destination copy.
set -eu

src=$1
dst=$2

cp "$src" "$dst"

# Read a FAT12 entry from FAT1 (sector 1, file offset 512) and
# print its 12-bit value in decimal. Even clusters: b0 |
# ((b1 & 0x0F) << 8); odd clusters: (b1 >> 4) | (b2 << 4).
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

for c in 84 86 88 90 92 94 96 98; do
    v=$(fat_value "$c")
    if [[ $v -ne 0 ]]; then
        echo "inject-copy-concat: cluster $c not free (FAT entry $v)" >&2
        exit 1
    fi
done

printf 'ONE' > /tmp/ONE.TXT
printf 'TWO' > /tmp/TWO.TXT
printf 'THREE' > /tmp/THREE.TXT
printf 'AB\x1aCD' > /tmp/ZED.TXT
printf 'P!' > /tmp/PRE.TXT
printf 'B\x1aXYZ' > /tmp/BIN.TXT
printf 'Q\x1aRS' > /tmp/ZED2.TXT
: > /tmp/EMPTY.TXT
for f in ONE.TXT TWO.TXT THREE.TXT ZED.TXT PRE.TXT BIN.TXT ZED2.TXT EMPTY.TXT; do
    echo "fixture $f: $(wc -c < /tmp/$f | tr -d ' ') bytes"
done
[[ $(wc -c < /tmp/ONE.TXT | tr -d ' ') == 3 ]] || { echo 'ONE.TXT size' >&2; exit 1; }
[[ $(wc -c < /tmp/ZED.TXT | tr -d ' ') == 5 ]] || { echo 'ZED.TXT size' >&2; exit 1; }
[[ $(wc -c < /tmp/BIN.TXT | tr -d ' ') == 5 ]] || { echo 'BIN.TXT size' >&2; exit 1; }
[[ $(wc -c < /tmp/ZED2.TXT | tr -d ' ') == 4 ]] || { echo 'ZED2.TXT size' >&2; exit 1; }

# FAT entries: each fixture cluster -> EOC. All even, so the
# entry is the low byte plus the low nibble of the next byte:
# write 0xFF then 0x0F (the next byte's high nibble belongs to
# the odd neighbour, which is 0 here and stays 0).
mark_eoc() {
    local c=$1
    local off=$((512 + c * 3 / 2))
    printf '\xff\x0f' | dd of="$dst" bs=1 seek="$off" conv=notrunc status=none
    printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((5120 + c * 3 / 2)) conv=notrunc status=none
}
for c in 84 86 88 90 92 94 96 98; do mark_eoc "$c"; done

# Data: cluster c at sector 33 + (c-2)*2.
dd if=/tmp/ONE.TXT   of="$dst" bs=512 seek=$(((33 + (84 - 2) * 2))) conv=notrunc status=none
dd if=/tmp/TWO.TXT   of="$dst" bs=512 seek=$(((33 + (86 - 2) * 2))) conv=notrunc status=none
dd if=/tmp/THREE.TXT of="$dst" bs=512 seek=$(((33 + (88 - 2) * 2))) conv=notrunc status=none
dd if=/tmp/ZED.TXT   of="$dst" bs=512 seek=$(((33 + (90 - 2) * 2))) conv=notrunc status=none
dd if=/tmp/PRE.TXT   of="$dst" bs=512 seek=$(((33 + (92 - 2) * 2))) conv=notrunc status=none
dd if=/tmp/BIN.TXT   of="$dst" bs=512 seek=$(((33 + (94 - 2) * 2))) conv=notrunc status=none
dd if=/tmp/ZED2.TXT  of="$dst" bs=512 seek=$(((33 + (96 - 2) * 2))) conv=notrunc status=none

# 32-byte directory entry: name(8) ext(3) attr(1) + 10 zero
# bytes (reserved/nt/ctime/cdate) + access date(2) + first
# cluster(2) + size(4).
make_entry() {
    local name=$1 ext=$2 size=$3 clus=$4
    printf '%-8s%-3s\x20' "$name" "$ext"
    printf '\0%.0s' {1..10}
    printf '\0\0\0\0'
    printf "$(printf '\\x%02x\\x%02x' $((clus & 0xFF)) $(( (clus >> 8) & 0xFF )))"
    printf "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x' $((size & 0xFF)) $(( (size >> 8) & 0xFF )) $(( (size >> 16) & 0xFF )) $(( (size >> 24) & 0xFF )))"
}

# Root directory is sector 19. Slots 0..4 hold the shipped
# files (DOS125, COMMAND, CONFIG, STARTUP, HELLO); slots 5
# and 6 hold the wildcard fixtures ALPHA/BETA only when the
# wildcard injector ran. This injector appends at slots 7..14
# (offsets 224..448), which are free in the shipped image.
make_entry ONE TXT 3 84   | dd of="$dst" bs=1 seek=$((19 * 512 + 224)) conv=notrunc status=none
make_entry TWO TXT 3 86   | dd of="$dst" bs=1 seek=$((19 * 512 + 256)) conv=notrunc status=none
make_entry THREE TXT 5 88 | dd of="$dst" bs=1 seek=$((19 * 512 + 288)) conv=notrunc status=none
make_entry ZED TXT 5 90   | dd of="$dst" bs=1 seek=$((19 * 512 + 320)) conv=notrunc status=none
make_entry PRE TXT 2 92   | dd of="$dst" bs=1 seek=$((19 * 512 + 352)) conv=notrunc status=none
make_entry BIN TXT 5 94   | dd of="$dst" bs=1 seek=$((19 * 512 + 384)) conv=notrunc status=none
make_entry ZED2 TXT 4 96  | dd of="$dst" bs=1 seek=$((19 * 512 + 416)) conv=notrunc status=none
make_entry EMPTY TXT 0 98 | dd of="$dst" bs=1 seek=$((19 * 512 + 448)) conv=notrunc status=none

echo "injected ONE/TWO/THREE/ZED/PRE/BIN/ZED2/EMPTY fixtures into $dst"
