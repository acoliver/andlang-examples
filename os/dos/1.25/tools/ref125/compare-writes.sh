#!/bin/bash
# Run tools/tests/fatorder.asm on the kernel built from MSDOS.ASM and on the
# AndLang kernel. Results, allocated clusters, sector write order, INT 24h
# calls and the final data disks must match.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
bash tools/ref125/build.sh
out=$PWD/build/compare-writes
rm -rf "$out"
mkdir -p "$out"
cp build/dos125.img "$out/port-a.img"
docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/ref125:/ref:ro" -v "$out:/results" -w /results qemutest:x86 bash -euo pipefail <<'GUEST'
t=/tools/tests
nasm -f bin -o boot.bin /tools/ref125/boot.asm
nasm -f bin -o bios.bin /tools/ref125/bios.asm
nasm -f bin -o PROBE.COM $t/fatorder.asm
perl $t/fatorder.pl system reference-a.img boot.bin bios.bin /ref/MSDOS.SYS PROBE.COM
printf 'PROBE\r\n' >AUTOEXEC.BAT
perl $t/fatdisk.pl add port-a.img PROBE.COM PROBE.COM
perl $t/fatdisk.pl add port-a.img AUTOEXEC.BAT AUTOEXEC.BAT
for kernel in reference port; do
    perl $t/fatorder.pl data $kernel-b.img
    status=0
    timeout 300 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -monitor none \
        -drive file=$kernel-a.img,if=floppy,index=0,format=raw \
        -drive file=$kernel-b.img,if=floppy,index=1,format=raw \
        -device isa-debug-exit,iobase=0xf4,iosize=4 -debugcon file:$kernel.log || status=$?
    sed -n '/^BEGIN/,/^END/p' $kernel.log | sed 's/ *$//' >$kernel.txt
    [[ $status -eq 1 ]] && grep -q '^END' $kernel.txt ||
        { echo "FAIL: $kernel probe did not finish (QEMU status $status)" >&2; tail -c 400 $kernel.log >&2; exit 1; }
done
diff -u reference.txt port.txt
perl $t/fatorder.pl same reference-b.img port-b.img
GUEST
echo "PASS: $(grep -c . "$out/port.txt") trace lines and the final data disks match the kernel built from MSDOS.ASM"
