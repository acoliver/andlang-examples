#!/bin/bash
# Run tools/tests/exitseg.asm on the kernel built from MSDOS.ASM and on the
# AndLang kernel. Both must leave a program through the exit address in the
# segment that CS holds, not the one in its PSP. INT 27h belongs to COMMAND.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
bash tools/ref125/build.sh
out=$PWD/build/compare-exit
rm -rf "$out"
mkdir -p "$out"
cp build/dos125.img "$out/port.img"
docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/ref125:/ref:ro" -v "$out:/results" -w /results qemutest:x86 bash -euo pipefail <<'GUEST'
t=/tools/tests
nasm -f bin -o boot.bin /tools/ref125/boot.asm
nasm -f bin -o bios.bin /tools/ref125/bios.asm
printf 'PROBE\r\n' >AUTOEXEC.BAT
bad=0
for case in 0 1; do
    nasm -f bin -DCASE=$case -o PROBE.COM $t/exitseg.asm
    perl $t/fatorder.pl system reference-$case.img boot.bin bios.bin /ref/MSDOS.SYS PROBE.COM
    cp port.img port-$case.img
    perl $t/fatdisk.pl add port-$case.img PROBE.COM PROBE.COM
    perl $t/fatdisk.pl add port-$case.img AUTOEXEC.BAT AUTOEXEC.BAT
    for kernel in reference port; do
        status=0
        timeout 60 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -monitor none \
            -drive file=$kernel-$case.img,if=floppy,index=0,format=raw \
            -device isa-debug-exit,iobase=0xf4,iosize=4 -debugcon file:$kernel-$case.log || status=$?
        used=$(grep -aoE '[CP]$' $kernel-$case.log | tail -1) || true
        echo "$kernel case $case: ${used:-none} (QEMU status $status)"
        [[ $status -eq 1 && $used == C ]] || bad=1
    done
done
[[ $bad -eq 0 ]] || { echo 'FAIL: exit address not taken from the segment in CS' >&2; exit 1; }
GUEST
echo 'PASS: INT 20h and AH=0 use the exit address in the CS segment, as in MSDOS.ASM'
