#!/bin/bash
# Characterize the AndLang guest only. Never mount a writable host disk.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'Run sh build.sh first' >&2; exit 1; }
docker run --rm -i --platform linux/amd64 --network none \
    -v "$PWD/build/dos125.img:/source.img:ro" -v "$PWD/tools/tests:/tests:ro" \
    -w /tmp qemutest:x86 bash -eu <<'GUEST'
fat() { perl /tests/fat12.pl "$@"; }
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=2 -DFATSIZ=9 \
    -DROOT=224 -DMEDIA=0xf0 /tests/blankfat.asm -o blank.img
cp blank.img b.img
for i in {0..33}; do
    printf -v name 'D%02d.DAT' "$i"
    printf '%s' "$name" >payload
    attr=20
    case $i in
        15) attr=02 ;;
        16) attr=04; perl -e 'print "X" x 1500' >>payload ;;
        32) attr=06 ;;
    esac
    fat b.img put "$name" payload "$attr"
done
fat b.img check
[[ $(fat b.img slots) == 190 ]]
cp b.img before.img

# Run only with the generated B: above. Report each checked return to
# QEMU's debug console. The second build contains no delete call.
cat >probe.asm <<'ASM'
cpu 8086
bits 16
org 100h
    mov dx, dta
    mov ah, 1ah
    int 21h
%ifndef COLD
    mov dx, last
    mov ah, 11h
    int 21h
    or al, al
    jnz fail
    cmp word [last+16], 33
    jne fail
    mov al, 'W'
    out 0e9h, al
    mov dx, mask
    mov ah, 13h
    int 21h
    or al, al
    jnz fail
    mov al, 'D'
    out 0e9h, al
    mov dx, mask
    mov ah, 13h
    int 21h
    cmp al, 0ffh
    jne fail
    mov al, 'R'
    out 0e9h, al
%endif
    mov dx, mask
    mov ah, 11h
    int 21h
    cmp al, 0ffh
    jne fail
    mov al, 'E'
    out 0e9h, al
    mov al, 16
    out 0f4h, al
fail:
    mov al, 17
    out 0f4h, al
    int 20h
last db 2, 'D33     DAT'
     times 25 db 0
mask db 0ffh, 0, 0, 0, 0, 0, 6, 2, '???????????'
     times 25 db 0
dta  times 40 db 0
ASM
printf 'PROBE\r\n' >AUTOEXEC.BAT
boot() {
    local expected=$1 status=0
    shift
    nasm -f bin "$@" probe.asm -o PROBE.COM
    cp /source.img a.img
    fat a.img put PROBE.COM PROBE.COM
    fat a.img put AUTOEXEC.BAT AUTOEXEC.BAT
    timeout -k 5 60 qemu-system-i386 -m 4 -nic none -boot a -no-reboot \
        -display none -monitor none -debugcon file:steps \
        -device isa-debug-exit,iobase=0xf4,iosize=1 \
        -drive file=a.img,if=floppy,format=raw,readonly=on \
        -drive file=b.img,if=floppy,format=raw || status=$?
    echo "Guest steps: $(cat steps), exit $status"
    [[ $status == 33 && $(cat steps) == "$expected" ]]
}
boot WDRE
fat b.img check
# Both FATs must match the blank disk. Only the first byte of each of
# the 34 directory entries may change outside those FATs.
cmp -n $((19*512)) blank.img b.img
perl -e '
    use strict;
    use warnings;
    open my $before, "<:raw", "before.img" or die $!;
    open my $after, "<:raw", "b.img" or die $!;
    seek $_, 19*512, 0 or die $! for ($before, $after);
    for my $i (0..33) {
        read($before, my $old, 32) == 32 or die "short fixture";
        read($after, my $new, 32) == 32 or die "short root";
        die "fixture slot $i" unless substr($old, 0, 11) eq sprintf("D%02d     DAT", $i);
        die "delete slot $i" unless $new eq "\xe5" . substr($old, 1);
    }
'
rest=$((19*512 + 34*32))
cmp before.img b.img "$rest" "$rest"
cp b.img deleted.img
boot E -DCOLD
cmp deleted.img b.img
echo 'PASS: AndLang characterization only, 34 entries across three sectors, both FATs free, cold search empty'
GUEST
