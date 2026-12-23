#!/bin/bash
# QEMU test for per-drive CHS geometry. Run from os/dos/1.25, optionally
# naming formats: tools/test-drive-geometry.sh 360k 720k
#
# For each format a disposable copy of build/dos125.img (1.44 MB, A:) is
# paired with a generated disk in B:. tools/tests/geommix.asm interleaves FCB
# writes and cross-track INT 26h writes between the drives, then a second cold
# boot of the same images reads everything back. The host also checks both
# FATs, file chains, contents and the raw sectors. The raw1440 case puts an
# all-zero disk in B: to cover absolute I/O without a BPB.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
mkdir -p build
run=$(mktemp -d "$PWD/build/drive-geometry.XXXXXXXX")
echo "Run: $run"
formats=${*:-160k 360k 720k 1200k 2880k raw1440}
failed=0

for format in $formats; do
    # SPT HEADS TOTAL SPC FATSIZ ROOT MEDIA
    case $format in
        160k) geometry='8 1 320 1 1 64 0xFE' ;;
        360k) geometry='9 2 720 2 2 112 0xFD' ;;
        720k) geometry='9 2 1440 2 3 112 0xF9' ;;
        1200k) geometry='15 2 2400 1 7 224 0xF9' ;;
        2880k) geometry='36 2 5760 2 9 240 0xF0' ;;
        raw1440) geometry='18 2 2880 0 0 0 0' ;;
        *) echo "unknown format $format" >&2; exit 2 ;;
    esac
    mkdir "$run/$format"
    cp build/dos125.img "$run/$format/a.img"
    if docker run --rm -i --platform linux/amd64 -e FORMAT="$format" -e GEOMETRY="$geometry" \
        -v "$PWD/tools:/tools:ro" -v "$run/$format:/results" -w /results qemutest:x86 bash -eu <<'EOF'
set -o pipefail
t=/tools/tests
read -r spt heads total spc fatsiz root media <<<"$GEOMETRY"
raw=
if [[ $FORMAT == raw1440 ]]; then
    raw=-DRAWONLY
    truncate -s $((total * 512)) b.img
else
    nasm -f bin -DSPT=$spt -DHEADS=$heads -DTOTAL=$total -DSPC=$spc -DFATSIZ=$fatsiz \
        -DROOT=$root -DMEDIA=$media -o b.img $t/blankfat.asm
fi
nasm -f bin -DBSPT=$spt -DBTOTAL=$total $raw -o GEOMMIX.COM $t/geommix.asm
printf 'GEOMMIX\r\n' >AUTOEXEC.BAT
perl $t/fatdisk.pl add a.img GEOMMIX.COM GEOMMIX.COM
perl $t/fatdisk.pl add a.img AUTOEXEC.BAT AUTOEXEC.BAT

screen() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//;/^$/d'
}
boot() {
    local name=$1 want=$2
    rm -f poll.bin
    : >$name.txt
    {
        for n in {1..180}; do
            echo "pmemsave 0xb8000 4000 poll.bin"
            echo 'pmemsave 0xb8000 2 flush.bin'
            sleep .5
            [[ -s poll.bin ]] || continue
            screen poll.bin >$name.txt
            if grep -Eq "FAIL|$want|Abort, Retry" $name.txt; then break; fi
        done
        sleep 1
        echo quit
    } | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
        -drive file=a.img,if=floppy,index=0,format=raw \
        -drive file=b.img,if=floppy,index=1,format=raw -monitor stdio >$name.log
    grep -q "$want" $name.txt || { cat $name.txt; echo "FAIL: $name boot lacks $want" >&2; exit 1; }
}
boot write 'GEOM WROTE'
boot verify 'GEOM VERIFIED'

perl $t/fatdisk.pl fats a.img
perl $t/fatdisk.pl file a.img GEOMA.BIN 0x40 64
perl $t/fatdisk.pl sectors a.img 0x50 $((2880 - 18 - 1)) 3
if [[ $FORMAT == raw1440 ]]; then
    # Only the three probe sectors of the blank disk may have changed.
    first=$((total - spt - 1))
    cmp -n $((first * 512)) b.img /dev/zero
    cmp -n $(((total - first - 3) * 512)) b.img /dev/zero $(((first + 3) * 512)) 0
    perl -e '
        open my $f, "<:raw", "b.img" or die; local $/; my $d = <$f>;
        for my $n (2861 .. 2863) {
            die "LBA $n differs\n" unless substr($d, 512 * $n, 512)
                eq pack("C*", map { (0x90 + $n + $_) & 255 } 0 .. 511);
        }'
else
    perl $t/fatdisk.pl fats b.img
    perl $t/fatdisk.pl file b.img GEOMB.BIN 0x80 64
    perl $t/fatdisk.pl sectors b.img 0x90 $((total - spt - 1)) 3
fi
EOF
    then
        echo "PASS $format: interleaved A:/B: writes persisted across a cold boot"
    else
        echo "FAIL $format" >&2
        failed=1
    fi
done
exit "$failed"
