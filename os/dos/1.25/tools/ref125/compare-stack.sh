#!/bin/bash
# DOS calls must not use more of the caller's stack than MSDOS.ASM does, since
# programs such as TRANS.COM leave only a few bytes. Measure both kernels with
# tools/tests/stackuse.asm.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
bash tools/ref125/build.sh
out=$PWD/build/compare-stack
rm -rf "$out"
mkdir -p "$out"
cp build/dos125.img "$out/port.img"
docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/ref125:/ref:ro" -v "$out:/results" -w /results qemutest:x86 bash -euo pipefail <<'GUEST'
t=/tools/tests
nasm -f bin -o boot.bin /tools/ref125/boot.asm
nasm -f bin -o bios.bin /tools/ref125/bios.asm
nasm -f bin -o PROBE.COM $t/stackuse.asm
printf 'PROBE\r\n' >AUTOEXEC.BAT
perl $t/fatorder.pl system reference.img boot.bin bios.bin /ref/MSDOS.SYS PROBE.COM
perl $t/fatdisk.pl add port.img PROBE.COM PROBE.COM
perl $t/fatdisk.pl add port.img AUTOEXEC.BAT AUTOEXEC.BAT
for kernel in reference port; do
    status=0
    timeout 180 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -monitor none \
        -drive file=$kernel.img,if=floppy,format=raw \
        -device isa-debug-exit,iobase=0xf4,iosize=4 -debugcon file:$kernel.log || status=$?
    grep -q '^END' $kernel.log ||
        { echo "FAIL: $kernel probe did not finish (QEMU status $status)" >&2; tail -c 400 $kernel.log >&2; exit 1; }
    grep '^STACK' $kernel.log >$kernel.txt
done
paste reference.txt port.txt
[[ $(wc -l <reference.txt) -eq 7 ]] || { echo 'FAIL: expected 7 measurements' >&2; exit 1; }
paste -d' ' reference.txt port.txt | while read -r _ name ref _ _ port; do
    (( 16#$port <= 16#$ref )) || { echo "FAIL: $name uses $((16#$port)) bytes of the caller's stack; the reference uses $((16#$ref))" >&2; exit 1; }
done
GUEST
echo "PASS: DOS calls use no more of the caller's stack than the kernel built from MSDOS.ASM"
