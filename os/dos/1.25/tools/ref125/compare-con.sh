#!/bin/bash
# Type the same lines into FCB reads of CON on the kernel built from MSDOS.ASM
# and on the AndLang kernel, and compare every status, count, record and FCB
# position. See tools/tests/conread.asm for the record sizes.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
bash tools/ref125/build.sh
out=$PWD/build/compare-con
rm -rf "$out"
mkdir -p "$out"
cp build/dos125.img "$out/port.img"
docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/ref125:/ref:ro" -v "$out:/results" -w /results qemutest:x86 bash -euo pipefail <<'GUEST'
t=/tools/tests
. $t/copy-lib.sh
nasm -f bin -o boot.bin /tools/ref125/boot.asm
nasm -f bin -DKEYBOARD -o bios.bin /tools/ref125/bios.asm
nasm -f bin -o PROBE.COM $t/conread.asm
printf 'PROBE\r\n' >AUTOEXEC.BAT
perl $t/fatorder.pl system reference.img boot.bin bios.bin /ref/MSDOS.SYS PROBE.COM
perl $t/fatdisk.pl add port.img PROBE.COM PROBE.COM
perl $t/fatdisk.pl add port.img AUTOEXEC.BAT AUTOEXEC.BAT
line() { type_keys "$1"; enter; }
feed() {
    local i
    for ((i = 0; i < 600; i++)); do
        ! grep -q READY "$kernel.log" 2>/dev/null || break
        sleep .1
    done
    for ((i = 0; i < 19; i++)); do line ab; line ''; line cde; line $'\x1aq'; done
    line ab
    line $'a\x1ab'; line $'\x1a'
    line "$(printf '%0127d' 7)"; line $'\x1a'
    sleep 10
    echo quit
}
for kernel in reference port; do
    status=0
    feed | timeout 400 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -monitor stdio \
        -drive file=$kernel.img,if=floppy,format=raw \
        -device isa-debug-exit,iobase=0xf4,iosize=4 -debugcon file:$kernel.log >monitor.log || status=$?
    grep -aq '^END' $kernel.log ||
        { echo "FAIL: $kernel probe did not finish (status $status)" >&2; tail -c 400 $kernel.log >&2; exit 1; }
    sed -n '/^RESULT/,/^END/p' $kernel.log >$kernel.txt
done
[[ $(grep -c '^C' reference.txt) -eq 23 ]] || die 'expected 23 cases'
diff -u reference.txt port.txt || die 'CON records differ'
GUEST
echo 'PASS: FCB reads of CON match the kernel built from MSDOS.ASM in 23 cases'
