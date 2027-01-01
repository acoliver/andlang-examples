#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/mutate-test
rm -f build/mutate-test/{poll,screen}.bin
docker run --rm -i --platform linux/amd64 -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/build/mutate-test:/out" -w /tmp qemutest:x86 bash -eu <<'EOF'
cp /source.img work.img
entry=$((19*512+3*32))
[[ $(dd if=work.img bs=1 skip=$entry count=11 status=none) == 'STARTUP BAT' ]]
read -r cluster < <(od -An -tu2 -j$((entry+26)) -N2 work.img)
read -r hello < <(od -An -tu2 -j$((entry+58)) -N2 work.img)
printf AUTOEXEC | dd of=work.img bs=1 seek=$entry conv=notrunc status=none
printf 'REN HELLO.COM TEST.COM\r\nTEST\r\nRENAME TEST.COM CONFIG.SYS\r\nDEL *.*\r\nTEST\r\nERASE TEST.COM\r\nDIR TEST.COM\r\nDEL TEST.COM\r\n\032' >job
size=$(wc -c <job)
((size < 256))
printf "$(printf '\\x%02x' "$size")" | dd of=work.img bs=1 seek=$((entry+28)) conv=notrunc status=none
dd if=job of=work.img bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none
{
    sleep 6
    echo 'sendkey n'
    sleep 4
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=work.img,if=floppy,format=raw -monitor stdio >/out/monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >screen.txt
cp screen.txt work.img /out/
cat screen.txt
# The Ctrl-Z after the last line reads as an empty line, so the prompt repeats.
diff -u - screen.txt <<'OUT'
DOS 1.25 kernel (bare-metal)
AndLang COMMAND
A:REN HELLO.COM TEST.COM
A:TEST
!
A:RENAME TEST.COM CONFIG.SYS
Duplicate file name or File not found
A:DEL *.*
Are you sure (Y/N)? n
A:TEST
!
A:ERASE TEST.COM
A:DIR TEST.COM
File not found
A:DEL TEST.COM
File not found
A:
A:
OUT
read -r marker < <(od -An -tu1 -j$((entry+32)) -N1 work.img)
((marker == 229))
for base in 512 5120; do
    read -r word < <(od -An -tu2 -j$((base+hello*3/2)) -N2 work.img)
    (( ((word >> (4*(hello%2))) & 4095) == 0 ))
done
cmp -n 96 /source.img work.img 9728 9728
echo 'PASS: rename, duplicate rejection, declined wildcard delete, erase, directory marker and both FAT copies'
EOF
