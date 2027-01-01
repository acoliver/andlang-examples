#!/bin/bash
# Batch argument substitution: %0..%9, %%, unknown %x, missing
# parameter, and delimiters. Run from os/dos/1.25.
#
# Reuses STARTUP.BAT's cluster on a disposable copy of
# build/dos125.img (renamed to ARGS.BAT) and runs it with
# arguments "one,two=three four". The batch body is:
#   REM [%0][%1][%2][%3][%4][%%][%x][%9]
# so the prompt echo must read:
#   A>REM [args][one][two][three][four][%][][]
# (COMMAND.ASM BATCOM/NEEDPARM: %0 is the command word as typed,
# %% becomes one literal %, %x is dropped, %9 is missing and
# dropped, delimiters split the parameters.) The trailing DIR
# HELLO proves batch mode still continues after substitution and
# then returns to the prompt.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/batch-args-test
rm -f build/batch-args-test/{poll,screen}.bin
docker run --rm -i --platform linux/amd64 -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/batch-args-test:/results" -w /tmp qemutest:x86 bash -eu <<'EOF'
cp /disk.img work.img
entry=$((19*512 + 3*32))
[[ $(dd if=work.img bs=1 skip=$entry count=11 status=none) == 'STARTUP BAT' ]]
read -r cluster < <(od -An -tu2 -j$((entry+26)) -N2 work.img)
printf 'ARGS    ' | dd of=work.img bs=1 seek=$entry conv=notrunc status=none
printf '%s\r\n' 'REM [%0][%1][%2][%3][%4][%%][%x][%9]' 'DIR HELLO' >job
printf '\x1a' >>job
size=$(wc -c <job)
printf "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x' $((size & 0xFF)) $(((size >> 8) & 0xFF)) $(((size >> 16) & 0xFF)) $(((size >> 24) & 0xFF)))" | dd of=work.img bs=1 seek=$((entry+28)) conv=notrunc status=none
dd if=job of=work.img bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none
{
    sleep 4
    echo 'sendkey ret'; sleep .2
    echo 'sendkey ret'; sleep .2
    for key in a r g s spc o n e comma t w o equal t h r e e spc f o u r ret; do
        echo "sendkey $key"; sleep .2
    done
    sleep 3
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 30 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=work.img,if=floppy,format=raw -monitor stdio >/results/monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >screen.txt
cp screen.txt /results/
cat screen.txt
grep -Fxq 'A>args one,two=three four' screen.txt || { echo 'batch launch echo missing' >&2; exit 1; }
grep -Fxq 'A>REM [args][one][two][three][four][%][][]' screen.txt || { echo 'batch substitution line wrong' >&2; exit 1; }
grep -Fxq 'A>DIR HELLO' screen.txt || { echo 'DIR HELLO batch echo missing' >&2; exit 1; }
grep -Fxq 'HELLO    COM        8' screen.txt || { echo 'DIR HELLO after substitution missing' >&2; exit 1; }
[[ $(tail -1 screen.txt) == 'A>' ]] || { echo 'final prompt is not A>' >&2; exit 1; }
echo 'PASS: %0 is the command word, %1..%4 split on comma/equals/space, %% literal, unknown and missing parameters dropped'
EOF
