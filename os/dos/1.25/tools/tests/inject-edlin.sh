#!/bin/bash
# Inject EDLIN.COM and an EDLIN fixture file into a temporary copy
# of the DOS 1.25 boot image. Runs inside the qemutest container
# (dd available). Usage: inject-edlin.sh <source-image> <edlin-com> <dest-image> [safety]
#
# With "safety" the load-safety fixtures (KEEP, LONG, MANY, BIG,
# BROKEN and MAX .TXT) are added at clusters 96..118 and 150..166;
# their contents stay in /tmp for the caller to compare against.
#
# Layout of the shipped image (verified against FAT1/root directory):
#   kernel chain 2..49, CONFIG.SYS at 50, STARTUP.BAT at 52,
#   HELLO.COM at 54, COMMAND.COM at 128. Clusters 80, 82, 84, 86
#   are free even clusters and are used here: EDLIN.COM (8512 bytes
#   = 9 clusters 80..88), SEED.TXT (cluster 90) and the two spare
#   clusters (92, 94) the editor needs when it saves NOTE.TXT and
#   renames SEED.TXT to SEED.BAK. Data sector for cluster c is
#   33 + (c-2)*2.
#
# SEED.TXT is the pre-existing file the editor loads, lists and
# rewrites: five CRLF-terminated lines plus a final Ctrl-Z.
# NOTE.TXT does not exist in the image; the test creates it.
#
# The source image is opened read-only by the caller and never
# modified; all writes go to the destination copy.
set -eu

src=$1
edlin=$2
dst=$3

cp "$src" "$dst"

# Read a FAT12 entry from FAT1 (sector 1, file offset 512) and print its
# 12-bit value in decimal. Even clusters: b0 | ((b1 & 0x0F) << 8);
# odd clusters: (b0 >> 4) | (b1 << 4) -- decode via the 16-bit word.
fat_value() {
    local n=$1
    local off=$((512 + n * 3 / 2))
    local b0 b1
    b0=$(dd if="$dst" bs=1 skip="$off" count=1 status=none | od -An -tu1 | tr -d ' ')
    b1=$(dd if="$dst" bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
    if (( n % 2 == 0 )); then
        echo $(( b0 | ((b1 & 0x0F) << 8) ))
    else
        echo $(( (b0 >> 4) | (b1 << 4) ))
    fi
}

for c in 80 82 84 86 88 90 92 94; do
    v=$(fat_value "$c")
    if [[ $v -ne 0 ]]; then
        echo "inject-edlin: cluster $c not free (FAT entry $v)" >&2
        exit 1
    fi
done

edlin_size=$(wc -c < "$edlin" | tr -d ' ')
if [[ $edlin_size -gt 9216 ]]; then
    echo "inject-edlin: EDLIN.COM is $edlin_size bytes, exceeds the 9-cluster fixture" >&2
    exit 1
fi

printf 'alpha one\r\n' > /tmp/SEED.TXT
printf 'beta two\r\n' >> /tmp/SEED.TXT
printf 'gamma three\r\n' >> /tmp/SEED.TXT
printf 'delta four\r\n' >> /tmp/SEED.TXT
printf 'omega five\r\n' >> /tmp/SEED.TXT
printf '\x1a' >> /tmp/SEED.TXT
seed_size=$(wc -c < /tmp/SEED.TXT | tr -d ' ')

# Write one 12-bit FAT entry into both FATs, preserving the shared
# nibble of the neighbouring entry (same even/odd packing as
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

# EDLIN.COM: chain 80 -> 81 -> ... -> 88 (EOC), one 1024-byte chunk
# per cluster, in file order.
clusters=9
c=80
while (( c < 80 + clusters )); do
    if (( c == 80 + clusters - 1 )); then
        fat_set "$c" 0xFFF 512
        fat_set "$c" 0xFFF 5120
    else
        fat_set "$c" $((c + 1)) 512
        fat_set "$c" $((c + 1)) 5120
    fi
    dd if="$edlin" ibs=1024 skip=$((c - 80)) count=1 of="$dst" obs=512 seek=$((33 + (c - 2) * 2)) conv=notrunc status=none
    c=$((c + 1))
done
# SEED.TXT: single cluster 90, end-of-chain.
fat_set 90 0xFFF 512
fat_set 90 0xFFF 5120
dd if=/tmp/SEED.TXT of="$dst" bs=512 seek=$((33 + (90 - 2) * 2)) conv=notrunc status=none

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
make_entry EDLIN COM "$edlin_size" 80 | dd of="$dst" bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none
make_entry SEED TXT "$seed_size" 90 | dd of="$dst" bs=1 seek=$((19 * 512 + 192)) conv=notrunc status=none

echo "injected EDLIN.COM ($edlin_size bytes @ clusters 80..88) and SEED.TXT ($seed_size bytes @ cluster 90) into $dst"

if [[ ${4:-} == safety ]]; then
    # repeat <char> <count>
    repeat() { printf '%*s' "$2" '' | tr ' ' "$1"; }
    # KEEP holds a line of exactly 255; LONG is one over that limit,
    # MANY one over 511 lines, BIG one over 16383 buffered bytes.
    # MAX sits exactly on both: 511 lines holding 16383 bytes.
    { printf 'first\r\n'; repeat k 255; printf '\r\nlast\r\n\x1a'; } > /tmp/KEEP.TXT
    { printf 'before\r\n'; repeat l 256; printf '\r\nafter\r\n\x1a'; } > /tmp/LONG.TXT
    { for i in {1..512}; do printf 'm\r\n'; done; printf '\x1a'; } > /tmp/MANY.TXT
    { for i in {1..64}; do repeat b 255; printf '\r\n'; done; repeat b 64; printf '\r\n\x1a'; } > /tmp/BIG.TXT
    for i in {1..200}; do printf 'broken %03d\r\n' "$i"; done > /tmp/BROKEN.TXT
    { for i in {1..510}; do repeat a 32; printf '\r\n'; done; repeat z 63; printf '\r\n\x1a'; } > /tmp/MAX.TXT

    # add_file <name> <first-cluster> <root-slot> [chain-length]:
    # a chain shorter than the directory size is a read error.
    add_file() {
        local name=$1 first=$2 slot=$3 size clusters c next v
        size=$(wc -c < "/tmp/$name.TXT" | tr -d ' ')
        clusters=${4:-$(((size + 1023) / 1024))}
        for ((c = first; c < first + clusters; c++)); do
            v=$(fat_value "$c")
            if [[ $v -ne 0 ]]; then
                echo "inject-edlin: cluster $c not free (FAT entry $v)" >&2
                exit 1
            fi
            next=$((c + 1))
            if (( next == first + clusters )); then next=$((0xFFF)); fi
            fat_set "$c" "$next" 512
            fat_set "$c" "$next" 5120
        done
        dd if="/tmp/$name.TXT" ibs=1024 count="$clusters" of="$dst" obs=512 seek=$((33 + (first - 2) * 2)) conv=notrunc status=none
        make_entry "$name" TXT "$size" "$first" | dd of="$dst" bs=1 seek=$((19 * 512 + slot * 32)) conv=notrunc status=none
    }
    add_file KEEP 96 7
    add_file LONG 97 8
    add_file MANY 98 9
    add_file BROKEN 100 10 1
    add_file BIG 102 11
    add_file MAX 150 12
fi
