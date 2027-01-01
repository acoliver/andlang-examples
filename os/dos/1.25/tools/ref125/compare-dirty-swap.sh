#!/bin/bash
# Replace the disk in B: while it has an unwritten sector and FAT, on a drive
# with no usable change line. Run tools/tests/dirtyswap.asm on the kernel built
# from MSDOS.ASM and on the AndLang kernel. After a reset, results and both disks
# must match. Without one, CLOSE differs in the way checked at the end.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
bash tools/ref125/build.sh
out=$PWD/build/compare-dirty-swap
rm -rf "$out"
mkdir -p "$out"
cp build/dos125.img "$out/port.img"
docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/ref125:/ref:ro" -v "$out:/results" -w /results qemutest:x86 bash -euo pipefail <<'GUEST'
t=/tools/tests
nasm -f bin -o boot.bin /tools/ref125/boot.asm
nasm -f bin -o bios.bin /tools/ref125/bios.asm
nasm -f bin -DSPT=8 -DHEADS=2 -DTOTAL=640 -DSPC=2 -DFATSIZ=1 -DROOT=112 -DMEDIA=0xFF -o one.img $t/blankfat.asm
cp one.img two.img
printf 'FIRST DISK\r\n' >one.txt
printf 'OTHER DISK\r\n' >two.txt
head -c 5000 /dev/zero | tr '\0' K >keep.txt
perl $t/fatdisk.pl add one.img SWAP.TXT one.txt
perl $t/fatdisk.pl add two.img SWAP.TXT two.txt
perl $t/fatdisk.pl add two.img KEEP.TXT keep.txt
printf 'PROBE\r\n' >AUTOEXEC.BAT
fat() { dd if="$1" bs=512 skip=1 count=2 status=none; }
for mode in reset open; do
    option=; [[ $mode == open ]] || option=-DRESET
    nasm -f bin $option -o PROBE.COM $t/dirtyswap.asm
    for kernel in reference port; do
        run=$mode-$kernel
        if [[ $kernel == reference ]]; then
            perl $t/fatorder.pl system $run-a.img boot.bin bios.bin /ref/MSDOS.SYS PROBE.COM
        else
            cp port.img $run-a.img
            perl $t/fatdisk.pl add $run-a.img PROBE.COM PROBE.COM
            perl $t/fatdisk.pl add $run-a.img AUTOEXEC.BAT AUTOEXEC.BAT
        fi
        cp one.img $run-one.img
        cp two.img $run-two.img
        : >$run.log
        status=0
        {
            for attempt in {1..480}; do
                ! grep -q '^READY' $run.log || break
                sleep .25
            done
            echo "change floppy1 /results/$run-two.img raw"
            sleep 1
            echo 'sendkey spc'
            for attempt in {1..240}; do
                ! grep -q '^END' $run.log || break
                sleep .25
            done
            sleep 1
            echo quit
        } | timeout 300 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -monitor stdio \
            -drive file=$run-a.img,if=floppy,index=0,format=raw \
            -drive file=$run-one.img,if=floppy,index=1,format=raw \
            -device isa-debug-exit,iobase=0xf4,iosize=4 -debugcon file:$run.log >$run-monitor.log || status=$?
        sed -n '/^BEGIN/,/^END/p' $run.log >$run.txt
        grep -q '^END' $run.txt ||
            { echo "FAIL: $run probe did not finish (QEMU status $status)" >&2; tail -c 400 $run.log >&2; exit 1; }
        echo "== $run"; cat $run.txt
        cmp -s <(fat two.img) <(fat $run-two.img) && echo 'FAT of the new disk: kept' || echo 'FAT of the new disk: overwritten'
    done
done
changed() { # the sectors in which two images differ
    cmp -l "$1" "$2" | awk '{ s = int(($1 - 1) / 512); if (!(s in seen)) { seen[s] = 1; printf "%s%d", sep, s; sep = " " } }'
}
expect() { [[ $2 == "$3" ]] || { echo "FAIL: $1: expected '$2', got '$3'" >&2; exit 1; }; }
sector() { dd if="$1" bs=512 skip="$2" count=1 status=none; }

diff -u reset-reference.txt reset-port.txt
for disk in one two; do perl $t/fatorder.pl same reset-reference-$disk.img reset-port-$disk.img; done

# Without a reset, the reference's CLOSE finds DIRTY.TXT in the directory sector
# it still holds from the old disk. It writes that sector and the old FAT to the
# new disk. The port reads the directory again, so CLOSE fails and only the
# unwritten data sector (12) reaches the new disk, as it does in the reference.
expect 'reference close' 'close 00' "$(grep '^close' open-reference.txt)"
expect 'port close' 'close FF' "$(grep '^close' open-port.txt)"
diff -u <(grep -v '^close' open-reference.txt) <(grep -v '^close' open-port.txt)
perl $t/fatorder.pl same open-reference-one.img open-port-one.img
expect 'sectors the reference changed' '1 2 3 12' "$(changed two.img open-reference-two.img)"
expect 'sectors the port changed' '12' "$(changed two.img open-port-two.img)"
cmp <(sector open-reference-two.img 12) <(sector open-port-two.img 12)
GUEST
echo 'PASS: after a swap with unwritten data and no change line, the port matches the kernel built from MSDOS.ASM, except that CLOSE does not write the old directory and FAT to the new disk'
