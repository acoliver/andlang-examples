#!/bin/bash
# QEMU test for DOS error codes, the failed sector and the bad-FAT signal.
# tools/tests/diskerr.asm injects INT 13h errors on a blank disk in B:. The
# shell then reads the damaged file and must report the bad FAT and return.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
run=$(mktemp -d "$PWD/build/disk-errors.XXXXXXXX")
trap 'rm -rf "$run"' EXIT
cp build/dos125.img "$run/a.img"
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" -v "$run:/results" -w /results qemutest:x86 bash -eu <<'GUEST'
set -o pipefail
t=/tools/tests
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=224 -DMEDIA=0xF0 \
    -o b.img $t/blankfat.asm
nasm -f bin -o DISKERR.COM $t/diskerr.asm
printf 'DISKERR\r\nTYPE B:ONE.BIN\r\n' >AUTOEXEC.BAT
perl $t/fatdisk.pl add a.img DISKERR.COM DISKERR.COM
perl $t/fatdisk.pl add a.img AUTOEXEC.BAT AUTOEXEC.BAT
screen() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//;/^$/d'
}
{
    for n in {1..120}; do
        echo 'pmemsave 0xb8000 4000 poll.bin'
        echo 'pmemsave 0xb8000 2 flush.bin'
        sleep .5
        [[ -s poll.bin ]] || continue
        screen poll.bin >screen.txt
        if grep -q '^FAIL' screen.txt; then break; fi
        if grep -q 'table bad' screen.txt && tail -1 screen.txt | grep -q '^A>$'; then break; fi
    done
    echo quit
} | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=a.img,if=floppy,index=0,format=raw \
    -drive file=b.img,if=floppy,index=1,format=raw -monitor stdio >monitor.log
cat screen.txt
grep -q '^ERRORS OK$' screen.txt || { echo 'FAIL: disk error probe did not pass' >&2; exit 1; }
grep -q '^File allocation table bad, drive B$' screen.txt || { echo 'FAIL: shell did not report the bad FAT' >&2; exit 1; }
tail -1 screen.txt | grep -q '^A>$' || { echo 'FAIL: no prompt after the bad FAT' >&2; exit 1; }
GUEST
echo 'PASS: DOS error codes, Retry and Ignore at the failed sector, and bad-FAT reporting'
