#!/bin/bash
# Build a disposable FAT12 image and require the FCB fixture's full marker.
set -euo pipefail
work=$(mktemp -d /tmp/ref125.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
nasm -f bin -o boot.bin /ref/boot.asm
nasm -f bin -o bios.bin /ref/bios.asm
nasm -f bin -o BNDRY.COM /shared/boundary.asm
[[ $(wc -c <bios.bin) -le 2560 && $(wc -c </build/MSDOS.SYS) -le 13312 ]]
dd if=/dev/zero of=d.img bs=512 count=640 status=none
put() { dd if="$1" of=d.img bs=512 seek="$2" conv=notrunc status=none; }
put boot.bin 0
put bios.bin 1
put /build/MSDOS.SYS 6
# FAT: kernel and fixture data files have independent, terminated chains.
declare -a fat=(0xFFE 0xFFF)
dir=$((34*512)); slot=0; c=2
add() {
    local name=$1 file=$2 size=$3 n=$(( ($3+1023)/1024 )) first=$c i
    for ((i=0;i<n;i++)); do
        local put_off=$((41+(c-2)*2))
        dd if="$file" of=d.img bs=512 skip=$((i*2)) count=2 seek=$put_off conv=notrunc status=none
        if ((i==n-1)); then fat[c]=0xFFF; else fat[c]=$((c+1)); fi
        c=$((c+1))
    done
    { printf '%-11s\x20' "$name"; printf '\0%.0s' {1..14}
      printf "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x\\x00\\x00' $((first&255)) $((first>>8)) $((size&255)) $((size>>8)))"; } |
      dd of=d.img bs=1 seek=$((dir+slot*32)) conv=notrunc status=none
    slot=$((slot+1))
}
head -c 2048 /dev/zero | tr '\0' '\314' >cc2
head -c 1024 cc2 >cc1
add 'BNDRY   COM' BNDRY.COM "$(wc -c <BNDRY.COM)"
add 'BND     DAT' cc2 2048
add 'BND2    DAT' cc1 1024
: >fat.bin
for ((i=0;i<c+1;i+=2)); do
    a=${fat[i]:-0}; b=${fat[i+1]:-0}
    printf "$(printf '\\x%02x\\x%02x\\x%02x' $((a&255)) $(( (a>>8) | ((b&15)<<4) )) $((b>>4)))" >>fat.bin
done
put fat.bin 32
put fat.bin 33
set +e
timeout 12 qemu-system-i386 -m 4 -nic none -drive file=d.img,if=floppy,format=raw -boot a -display none \
    -no-reboot -debugcon file:out.log -monitor none
status=$?
set -e
[[ $status -eq 124 ]] || { echo "unexpected QEMU exit status: $status" >&2; exit 1; }
actual=$(cat out.log)
expected='KABCDEFGHIJKL MNOPQRSTUVWXYZ0123'
[[ "$actual" == *"$expected"* ]] || { printf 'missing FCB success marker; observed <%s>\n' "$actual" >&2; exit 1; }
printf 'reference FCB probe: %s\n' "$actual"
[[ $(wc -c <BNDRY.COM) -gt 256 ]] || { echo 'boundary fixture missing expected COM payload' >&2; exit 1; }
