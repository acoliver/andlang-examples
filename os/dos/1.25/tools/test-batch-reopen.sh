#!/bin/bash
# Regression for replacing the currently executing batch and reopening it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/batch-reopen-test
cp build/dos125.img build/batch-reopen-test/work.img
image=build/batch-reopen-test/work.img
entry=$((19*512 + 3*32))
[[ $(dd if="$image" bs=1 skip="$entry" count=11 status=none) == 'STARTUP BAT' ]]
cluster=$(od -An -tu2 -j$((entry+26)) -N2 "$image" | tr -d ' ')
printf 'REOPEN  BAT' | dd of="$image" bs=1 seek="$entry" conv=notrunc status=none
filler=''
for _ in {1..6}; do filler+=$'REM 12345678901234567890\r\n'; done
replacement=$'COPY REPL.BAT REOPEN.BAT\r\n'"$filler"$'DIR %1  \r\n'
original=$'COPY REPL.BAT REOPEN.BAT\r\n'"$filler"$'DIR OLD \r\n'
printf '%s' "$original" | dd of="$image" bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none
# Cluster 80 and root entry 5 are reserved for this fixture.
printf '\xff\x0f' | dd of="$image" bs=1 seek=$((512+120)) conv=notrunc status=none
printf 'REPL    BAT\x20' | dd of="$image" bs=1 seek=$((19*512+160)) conv=notrunc status=none
printf '\0%.0s' {1..14} | dd of="$image" bs=1 seek=$((19*512+172)) conv=notrunc status=none
printf '\x50\x00' | dd of="$image" bs=1 seek=$((19*512+186)) conv=notrunc status=none
size=${#replacement}
printf '%08x' "$size" >build/batch-reopen-test/size.hex
hex=$(cat build/batch-reopen-test/size.hex)
printf '%b' "\\x${hex:6:2}\\x${hex:4:2}\\x${hex:2:2}\\x${hex:0:2}" | dd of="$image" bs=1 seek=$((19*512+188)) conv=notrunc status=none
printf '%s' "$replacement" | dd of="$image" bs=512 seek=189 conv=notrunc status=none
docker run --rm -i --platform linux/amd64 -v "$PWD/$image:/disk.img:ro" -v "$PWD/build/batch-reopen-test:/results" -w /results qemutest:x86 bash -euo pipefail <<'EOF'
{
    sleep 4
    echo 'sendkey ret'; sleep .2; echo 'sendkey ret'; sleep .2
    for key in r e o p e n spc h e l l o ret; do echo "sendkey $key"; sleep .15; done
    for attempt in {1..35}; do
        echo "pmemsave 0xb8000 4000 screen-$attempt.bin"; sleep .3
        if [[ -s screen-$attempt.bin ]] && od -An -v -tu1 screen-$attempt.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | grep -Fq 'HELLO.COM 8'; then break; fi
    done
    echo stop; echo 'pmemsave 0xb8000 4000 screen.bin'; echo quit
} | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -drive file=/disk.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
grep -Fxq 'A>DIR hello' screen.txt
grep -Fxq 'HELLO.COM 8' screen.txt
EOF
echo 'PASS: replacement batch cursor advanced beyond 128 bytes and expanded %1 after reopening'
