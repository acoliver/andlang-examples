#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/copy-test
rm -f build/copy-test/{poll,screen}.bin
docker run --rm -i --platform linux/amd64 -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/build/copy-test:/out" -w /tmp qemutest:x86 bash -eu <<'EOF'
cp /source.img work.img
entry=$((19*512+3*32))
[[ $(dd if=work.img bs=1 skip=$entry count=11 status=none) == 'STARTUP BAT' ]]
read -r cluster < <(od -An -tu2 -j$((entry+26)) -N2 work.img)
printf AUTOEXEC | dd of=work.img bs=1 seek=$entry conv=notrunc status=none
printf 'COPY HELLO.COM RUN.COM\r\nCOPY RUN.COM A:RUN.COM\r\nCOPY NONE.COM RUN.COM\r\nRUN\r\nCOPY AUTOEXEC.BAT JOB.TXT\r\nDIR JOB.TXT\r\n\032' >job
size=$(wc -c <job)
((size < 256))
printf "$(printf '\\x%02x' "$size")" | dd of=work.img bs=1 seek=$((entry+28)) conv=notrunc status=none
dd if=job of=work.img bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none
{
    sleep 10
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=work.img,if=floppy,format=raw -monitor stdio >/out/monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >screen.txt
cp screen.txt work.img /out/
cat screen.txt
grep -Fx 'File cannot be copied onto itself' screen.txt
! grep -Fxq 'File not found' screen.txt
awk '/^!$/ {mark=1} mark && /^A:COPY AUTOEXEC\.BAT JOB\.TXT$/ {found=1} END {exit !found}' screen.txt
grep -Eq "^$(printf 'JOB      TXT%9d' "$size")  (1[0-2]| [1-9])-(3[01]|[12][0-9]|0[1-9])-[0-9][0-9]  (1[0-2]| [1-9]):[0-5][0-9][ap]$" screen.txt
[[ $(grep -Fxc '        1 File(s) copied' screen.txt) == 2 ]]
[[ $(tail -1 screen.txt) == 'A:' ]]
read -r run < <(od -An -tu2 -j$((entry+90)) -N2 work.img)
read -r txt < <(od -An -tu2 -j$((entry+122)) -N2 work.img)
printf '\xb4\x02\xb2\x21\xcd\x21\xcd\x20' | cmp -n 8 - work.img 0 "$(((33+(run-2)*2)*512))"
cmp -n "$size" job work.img 0 "$(((33+(txt-2)*2)*512))"
job_time=$(od -An -tu2 -j$((entry+118)) -N2 work.img | tr -d ' ')
job_date=$(od -An -tu2 -j$((entry+120)) -N2 work.img | tr -d ' ')
job_size=$(od -An -tu4 -j$((entry+124)) -N4 work.img | tr -d ' ')
[[ $job_size -eq $size ]] || { echo "JOB.TXT directory size is $job_size, expected $size" >&2; exit 1; }
[[ $job_time -ne 0 && $job_date -ne 0 ]] || { echo "JOB.TXT timestamp is zero (time=$job_time date=$job_date)" >&2; exit 1; }
(( (job_time >> 11) <= 23 && ((job_time >> 5) & 63) <= 59 && (job_time & 31) <= 29 ))
(( ((job_date >> 9) & 127) <= 119 && ((job_date >> 5) & 15) >= 1 && ((job_date >> 5) & 15) <= 12 && (job_date & 31) >= 1 && (job_date & 31) <= 31 ))
echo 'PASS: binary COPY, same-file and missing-source protection, execution and partial final record'
EOF
