#!/bin/bash
# Inject the TYPE block-read fixtures into a temporary copy of the DOS
# 1.25 boot image. Runs inside the qemutest container (dd available).
# Usage: inject-type.sh <source-image> <dest-image>
#
# Layout of the shipped image (verified against FAT1/root directory):
#   kernel chain 2..49, CONFIG.SYS at 50, AUTOEXEC.BAT at 52,
#   HELLO.COM at 54. Clusters 80 and 82 are the first free even
#   clusters and are used here. Data sector for cluster c is
#   33 + (c-2)*2.
#
# LONG.TXT at cluster 80 is 151 bytes: 141 readable bytes (three
# 64-byte DTA blocks: two full, then a 13-byte final short read),
# then a Ctrl-Z byte, then a 9-byte forbidden suffix that must not
# print. The directory entry records the full 151-byte size, so a
# reader that ignores the returned CX or the Ctrl-Z stop prints the
# suffix. The readable lines are CRLF-terminated, so each lands on
# its own VGA row.
#
# The source image is opened read-only by the caller and never
# modified; all writes go to the destination copy.
set -eu

src=$1
dst=$2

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

for c in 80 82; do
    v=$(fat_value "$c")
    if [[ $v -ne 0 ]]; then
        echo "inject-type: cluster $c not free (FAT entry $v)" >&2
        exit 1
    fi
done

# LONG.TXT: readable lines sum to 141 bytes (15+19+13+15+19+17+12+15
# text bytes plus 8 CRLF pairs), then Ctrl-Z, then FORBIDDEN.
printf 'BLOCK-ONE-BEGIN\r\n' > /tmp/LONG.TXT
printf 'BLOCK-ONE-CONTINUES\r\n' >> /tmp/LONG.TXT
printf 'BLOCK-ONE-END\r\n' >> /tmp/LONG.TXT
printf 'BLOCK-TWO-BEGIN\r\n' >> /tmp/LONG.TXT
printf 'BLOCK-TWO-CONTINUES\r\n' >> /tmp/LONG.TXT
printf 'BLOCK-THREE-BEGIN\r\n' >> /tmp/LONG.TXT
printf 'PARTIAL-READ\r\n' >> /tmp/LONG.TXT
printf 'BLOCK-THREE-END\r\n' >> /tmp/LONG.TXT
printf '\x1a' >> /tmp/LONG.TXT
printf 'FORBIDDEN' >> /tmp/LONG.TXT
size=$(wc -c < /tmp/LONG.TXT | tr -d ' ')
if [[ $size -ne 151 ]]; then
    echo "inject-type: LONG.TXT is $size bytes, expected 151" >&2
    exit 1
fi
readable=$(( size - 1 - 9 ))
if [[ $readable -ne 141 ]]; then
    echo "inject-type: readable text is $readable bytes, expected 141" >&2
    exit 1
fi
# The Ctrl-Z must be the 142nd byte (index 141), inside the third
# 64-byte block (bytes 128..140 are the 13-byte short read), so the
# third read returns actual=13 with status 1 and the suffix is the
# only thing past the stop byte.
cz=$(dd if=/tmp/LONG.TXT bs=1 skip=141 count=1 status=none | od -An -tu1 | tr -d ' ')
if [[ $cz -ne 26 ]]; then
    echo "inject-type: byte 141 is $cz, expected 26 (Ctrl-Z)" >&2
    exit 1
fi

# SHORT.TXT at cluster 82: a single short read of 9 bytes (fewer
# than the 64 requested), with no Ctrl-Z; status 1 ends the loop.
printf 'SHORT-TXT' > /tmp/SHORT.TXT
short_size=$(wc -c < /tmp/SHORT.TXT | tr -d ' ')
if [[ $short_size -ne 9 ]]; then
    echo "inject-type: SHORT.TXT is $short_size bytes, expected 9" >&2
    exit 1
fi

# FAT entries: cluster 80 -> EOC, cluster 82 -> EOC. Both even, so
# the entry is the low byte plus the low nibble of the next byte:
# write 0xFF then 0x0F (the next byte's high nibble belongs to the
# odd neighbour, which is 0 here and stays 0).
printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((512 + 120)) conv=notrunc status=none
printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((512 + 123)) conv=notrunc status=none
# Mirror into FAT2 (sector 10).
printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((5120 + 120)) conv=notrunc status=none
printf '\xff\x0f' | dd of="$dst" bs=1 seek=$((5120 + 123)) conv=notrunc status=none

# Data: cluster 80 at sector 189, cluster 82 at sector 193.
dd if=/tmp/LONG.TXT of="$dst" bs=512 seek=189 conv=notrunc status=none
dd if=/tmp/SHORT.TXT of="$dst" bs=512 seek=193 conv=notrunc status=none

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
# append the fixtures in slots 5 and 6 (offsets 160 and 192).
make_entry LONG TXT "$size" 80 | dd of="$dst" bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none
make_entry SHORT TXT "$short_size" 82 | dd of="$dst" bs=1 seek=$((19 * 512 + 192)) conv=notrunc status=none

echo "injected LONG.TXT ($size bytes @ cluster 80) and SHORT.TXT ($short_size bytes @ cluster 82) into $dst"
