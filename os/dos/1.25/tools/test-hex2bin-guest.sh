#!/bin/bash
# Guest HEX2BIN.COM regression: inject the AndLang HEX2BIN.COM and a
# freshly generated Intel HEX fixture into a disposable copy of the
# boot image, run it under QEMU, and verify the .COM it writes on
# disk. The fixture exercises the historical behaviour the native
# tool now defaults to: a bad checksum and a type-2 record are
# accepted, the type byte is discarded, a zero-count record ends
# conversion, and the -0100h default puts 0100h data at byte 0.
# HEX2BIN.COM spans four 1024-byte clusters (80->81->82->83, EOC
# only on 83); SAMPLE.HEX sits at cluster 84. FAT entries share
# bytes between neighbours, so the chain is written with the
# nibble-preserving fat_set below, never with raw 2-byte writes.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
[[ -f build/hex2bin/HEX2BIN.COM ]] || { echo 'error: build/hex2bin/HEX2BIN.COM missing; run bash hex2bin/build.sh first' >&2; exit 1; }
mkdir -p build/hex2bin-test
rm -f build/hex2bin-test/{poll,screen}.bin

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/build/hex2bin/HEX2BIN.COM:/hex2bin.com:ro" \
    -v "$PWD/build/hex2bin-test:/out" \
    -w /out qemutest:x86 bash -eu <<'EOF'
# Fresh fixture: two records at 0100h (bad checksum on the first)
# and 0104h (type 2, which the reference discards), then a
# zero-count record that ends conversion. Default -0100h puts the
# bytes at offsets 0..5 with a two-byte zero hole.
printf ':02010000010203\n:02010402AABB96\n:00000001FF\n' > SAMPLE.HEX
# Expected output: 01 02 00 00 AA BB (six bytes).
printf '\001\002\000\000\252\273' > expected.bin
cp /source.img test.img
# Write one 12-bit FAT entry at base+n*3/2, preserving the shared
# nibble of the neighbouring entry (FAT1 base 512, FAT2 base 5120).
fat_set() {
    local n=$1 value=$2 base=$3
    local off=$((base + n * 3 / 2))
    local b0 b1
    if (( n % 2 == 0 )); then
        b1=$(dd if=test.img bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
        printf "$(printf '\\x%02x' $((value & 0xFF)))" | dd of=test.img bs=1 seek="$off" conv=notrunc status=none
        printf "$(printf '\\x%02x' $(((b1 & 0xF0) | ((value >> 8) & 0x0F))))" | dd of=test.img bs=1 seek=$((off + 1)) conv=notrunc status=none
    else
        b0=$(dd if=test.img bs=1 skip="$off" count=1 status=none | od -An -tu1 | tr -d ' ')
        printf "$(printf '\\x%02x' $((((value << 4) & 0xF0) | (b0 & 0x0F))))" | dd of=test.img bs=1 seek="$off" conv=notrunc status=none
        printf "$(printf '\\x%02x' $((value >> 4)))" | dd of=test.img bs=1 seek=$((off + 1)) conv=notrunc status=none
    fi
}
# Chain 80->81->82->83->EOC for HEX2BIN.COM; EOC for SAMPLE.HEX.
for base in 512 5120; do
    fat_set 80 81 "$base"; fat_set 81 82 "$base"; fat_set 82 83 "$base"
    fat_set 83 0xFFF "$base"; fat_set 84 0xFFF "$base"
done
# One cluster per dd: ibs=1024 (input blocks), obs=512 (seek in
# sectors). Cluster c starts at sector 33 + (c-2)*2.
dd if=/hex2bin.com of=test.img ibs=1024 obs=512 skip=0 count=1 seek=189 conv=notrunc status=none
dd if=/hex2bin.com of=test.img ibs=1024 obs=512 skip=1 count=1 seek=191 conv=notrunc status=none
dd if=/hex2bin.com of=test.img ibs=1024 obs=512 skip=2 count=1 seek=193 conv=notrunc status=none
dd if=/hex2bin.com of=test.img ibs=1024 obs=512 skip=3 count=1 seek=195 conv=notrunc status=none
dd if=SAMPLE.HEX of=test.img bs=512 seek=197 conv=notrunc status=none
# 32-byte directory entry at root sector 19, slot 5 (HEX2BIN)
# and slot 6 (SAMPLE).
make_entry() {
    local name=$1 ext=$2 size=$3 clus=$4 slot=$5
    printf '%-8s%-3s\x20' "$name" "$ext" | dd of=test.img bs=1 seek=$((19*512 + slot*32)) conv=notrunc status=none
    printf '\0%.0s' {1..10} | dd of=test.img bs=1 seek=$((19*512 + slot*32 + 12)) conv=notrunc status=none
    printf "$(printf '\\x%02x\\x%02x' $((clus & 0xFF)) $(((clus >> 8) & 0xFF)))" | dd of=test.img bs=1 seek=$((19*512 + slot*32 + 26)) conv=notrunc status=none
    printf "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x' $((size & 0xFF)) $(((size >> 8) & 0xFF)) $(((size >> 16) & 0xFF)) $(((size >> 24) & 0xFF)))" | dd of=test.img bs=1 seek=$((19*512 + slot*32 + 28)) conv=notrunc status=none
}
size=$(wc -c < /hex2bin.com | tr -d ' ')
make_entry HEX2BIN COM "$size" 80 5
hsize=$(wc -c < SAMPLE.HEX | tr -d ' ')
make_entry SAMPLE HEX "$hsize" 84 6
{
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 date-$attempt.bin"
        sleep .3
        if [[ -s date-$attempt.bin ]] && od -An -v -tu1 date-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new date:'; then break; fi
    done
    echo 'sendkey ret'
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 time-$attempt.bin"
        sleep .3
        if [[ -s time-$attempt.bin ]] && od -An -v -tu1 time-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new time:'; then break; fi
    done
    echo 'sendkey ret'
    sleep 1
    for key in h e x 2 b i n spc s a m p l e dot h e x spc o u t dot c o m ret; do echo "sendkey $key"; sleep .2; done
    # Wait for the fresh prompt on its own row: the child returning
    # prints a bare 'A>' line, unlike the echo of the typed command.
    returned=0
    for attempt in {1..20}; do
        sleep .5
        echo "pmemsave 0xb8000 4000 poll-$attempt.bin"
        sleep .3
        if [[ -s poll-$attempt.bin ]] && od -An -v -tu1 poll-$attempt.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -qx 'A>'; then
            returned=1
            break
        fi
    done
    [[ $returned == 1 ]] || { echo 'HEX2BIN did not return to the prompt' >&2; exit 1; }
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 60 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
grep -qx 'A>' screen.txt || { echo 'fresh prompt missing' >&2; exit 1; }
# Locate the OUT.COM directory entry and verify its first cluster
# and size, then compare the file bytes in the data area.
entry=$((19*512))
# Walk slots in order; zero bytes are directory terminators, so a
# null-stripped scan would skip the terminator and match the first
# entry again. Compare the raw 11 bytes with od instead.
found=0
for ((slot=0; slot<224; slot++)); do
    off=$((entry + slot*32))
    first=$(dd if=test.img bs=1 skip=$off count=1 status=none | od -An -tu1 | tr -d ' ')
    [[ $first == 0 ]] && break
    [[ $first == 229 ]] && continue
    name=$(dd if=test.img bs=1 skip=$off count=11 status=none | od -An -v -tu1 | tr -s ' ' | sed 's/^ //;s/ $//')
    if [[ $name == '79 85 84 32 32 32 32 32 67 79 77' ]]; then found=$off; break; fi
done
[[ -n $found ]] || { echo 'OUT.COM directory entry not created' >&2; exit 1; }
read -r cluster < <(od -An -tu2 -j$((found+26)) -N2 test.img)
read -r size < <(od -An -tu4 -j$((found+28)) -N4 test.img)
echo "OUT.COM: $size bytes at cluster $cluster"
((cluster >= 2 && size == 6)) || { echo 'OUT.COM size/cluster wrong' >&2; exit 1; }
cmp -n 6 expected.bin test.img 0 "$(((33+(cluster-2)*2)*512))" || { echo 'OUT.COM bytes differ from expected' >&2; exit 1; }
echo 'PASS: guest HEX2BIN converted SAMPLE.HEX to OUT.COM with the -0100h default, zero-filled hole, bad checksum and type-2 record accepted'
EOF
