#!/bin/bash
# QEMU test for FAT mirror read recovery. Run from os/dos/1.25.
#
# tools/tests/fatrecover.asm runs from AUTOEXEC.BAT on a disposable copy of
# build/dos125.img, with a generated 1.44 MB data disk in B:. It injects FAT
# read faults through INT 13h and proves:
#   - an unreadable first FAT is recovered from the mirror without INT 24h,
#     for both reads and allocation;
#   - when every copy fails, INT 24h reports a FAT read on B: and Retry,
#     Ignore and Abort are honoured;
#   - a failed load never leaves another drive using a clobbered FAT.
# The batch file then TYPEs a marker from B: to show the system survived.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
mkdir -p build
run=$(mktemp -d "$PWD/build/fat-recovery.XXXXXXXX")
echo "Run: $run"
cp build/dos125.img "$run/a.img"

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" -v "$run:/results" -w /results qemutest:x86 bash -eu <<'EOF'
set -o pipefail
t=/tools/tests
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=224 -DMEDIA=0xF0 \
    -o b.img $t/blankfat.asm
nasm -f bin -o FATREC.COM $t/fatrecover.asm
printf 'FATREC\r\nTYPE B:MARK.TXT\r\n' >AUTOEXEC.BAT
printf 'AFTER-ABORT-OK\r\n' >MARK.TXT
perl $t/fatdisk.pl add a.img FATREC.COM FATREC.COM
perl $t/fatdisk.pl add a.img AUTOEXEC.BAT AUTOEXEC.BAT
perl $t/fatdisk.pl add b.img MARK.TXT MARK.TXT

screen() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//;/^$/d'
}
{
    for n in {1..120}; do
        echo "pmemsave 0xb8000 4000 poll.bin"
        echo 'pmemsave 0xb8000 2 flush.bin'
        sleep .5
        [[ -s poll.bin ]] || continue
        screen poll.bin >screen.txt
        if grep -Eq '^FAIL|^AFTER-ABORT-OK$' screen.txt; then break; fi
    done
    sleep 1
    echo 'pmemsave 0 131072 low.bin'
    echo quit
} | timeout 90 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=a.img,if=floppy,index=0,format=raw \
    -drive file=b.img,if=floppy,index=1,format=raw -monitor stdio >monitor.log

cat screen.txt
grep -q '^RECOVER OK$' screen.txt || { echo 'FAIL: recovery probe did not pass' >&2; exit 1; }
grep -q '^AFTER-ABORT-OK$' screen.txt || { echo 'FAIL: B: unusable after Abort' >&2; exit 1; }
if grep -q '^FAIL' screen.txt; then echo 'FAIL: probe printed a failure' >&2; exit 1; fi
perl $t/fatdisk.pl fats a.img
perl $t/fatdisk.pl fats b.img
perl $t/fatdisk.pl file a.img FILEA.BIN 0x10 4
perl $t/fatdisk.pl file b.img FILEB.BIN 0x20 4
perl $t/fatdisk.pl file b.img NEWB.BIN 0x30 4
EOF
echo 'PASS: FAT mirror recovery, INT 24h Retry/Ignore/Abort on total FAT failure, and persisted files with matching FATs'
perl tools/kernel-stack.pl build/dos125_bm.map "$run/low.bin"
