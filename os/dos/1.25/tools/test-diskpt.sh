#!/bin/bash
# Focused QEMU regression test for the DOS 1.25 INT 21h allocation
# and disk parameter queries: AH=1Bh (allocation info, current
# drive), AH=1Ch (allocation info, explicit drive) and AH=1Fh (disk
# parameter block). Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125.img,
# injects the test-only NASM fixture (tools/tests/diskpt.asm),
# boots the copy in QEMU, drives the shell with sendkey, and
# asserts on the VGA text screen. The original image is opened
# read-only and is never modified; QEMU runs with snapshot=on on
# the copy as well.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/diskpt-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/diskpt-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-diskpt.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img
rm -f screen.bin screen.txt

# Drive the shell: DISKPT, then DIR to prove the shell regained
# control after the AH=00h terminate.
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
    for key in d i s k p t ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -Fxq 'A:diskpt' screen.txt || { echo 'DISKPT did not run' >&2; exit 1; }
# The fixture prints its step markers on the prompt line, then 'P'
# and the shell re-prompts for DIR.
awk '/^FAT[+]DPB OK$/ {mark=1} mark && /^A:dir$/ {found=1} END {exit !found}' screen.txt || { echo 'Allocation/DPB markers missing' >&2; exit 1; }
grep -Fq 'DISKPT   COM' screen.txt || { echo 'DIR after DISKPT missing fixture' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: AH=1Bh and AH=1Ch return the allocation summary (sectors/cluster, FAT pointer, bytes/sector, total) and reject invalid drives without touching registers'
echo 'PASS: AH=1Fh returns the packed 20-byte DPBLOCK with BPB geometry and a live FAT pointer'
echo 'PASS: ordinary operation (current drive, console output) still works after the queries'
EOF
