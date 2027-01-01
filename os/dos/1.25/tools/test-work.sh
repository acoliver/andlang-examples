#!/bin/bash
# Start with the distribution, and create every input at the guest keyboard.
set -eu
cd "$(dirname "$0")/.."
run=$(mktemp -d "$PWD/build/work-test.XXXXXXXX")
echo "$run"
cp build/work.img "$run/saved.img"
docker run --rm -i --platform linux/amd64 -v "$run:/results" -w /results qemutest:x86 bash -eu <<'EOF'
set -o pipefail
keys() { local k; for k in "$@"; do echo "sendkey $k 40"; sleep .12; done; }
line() { keys "$@" ret; }
expect() {
    local step=$1 pattern=$2 f
    for n in {1..90}; do
        f="$step-$n.bin"
        echo "pmemsave 0xb8000 4000 $f"
        echo 'pmemsave 0xb8000 2 flush.bin'
        sleep .25
        [[ -s $f ]] || continue
        od -An -v -tu1 "$f" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//;/^$/d' > "$step.txt"
        if tail -1 "$step.txt" | grep -Eiq "$pattern"; then cat "$step.txt" >&2; return; fi
    done
    cat "$step.txt" >&2
    echo "Failed $step: $pattern" >&2
    echo quit
    exit 1
}
boot() {
    timeout 360 qemu-system-i386 -m 4 -boot a -nic none -no-reboot -display none -rtc base=2024-02-29T17:48:20,clock=vm -drive file=saved.img,if=floppy,format=raw -monitor stdio >"$1.log"
}
{
    expect boot '^A:$'
    line e d l i n spc p r o o f dot z 8 0
    expect edit '\*$'
    line i
    expect insert '1:$'
    line spc o r g spc 1 0 0 h
    line spc l d spc e comma 4 1 h
    line spc l d spc c comma 2
    line spc c a l l spc 5
    line spc r e t
    expect written '6:$'
    line
    expect inserted '\*$'
    line w
    expect saved '\*$'
    line e
    expect shell '^A:$'
    line t r a n s spc p r o o f
    expect trans '^A:$'
    line t y p e spc p r o o f dot a s m
    expect source '^A:$'
    line a s m spc p r o o f
    expect asm '^A:$'
    line t y p e spc p r o o f dot h e x
    expect hex '^A:$'
    line h e x 2 b i n spc p r o o f
    expect convert '^A:$'
    line p r o o f
    expect execute '^A:$'
    tail -2 execute.txt | grep -qx A
    line c o p y spc p r o o f dot z 8 0 spc s a v e d dot t x t
    expect copy '^A:$'
    echo quit
} | boot first
{
    expect cold '^A:$'
    line t y p e spc s a v e d dot t x t
    expect reopen '^A:$'
    line p r o o f
    expect rerun '^A:$'
    tail -2 rerun.txt | grep -qx A
    echo quit
} | boot second
grep -iq '^ ld e,41h' reopen.txt
EOF
perl - "$run/saved.img" <<'EOF'
use strict;
use warnings;
open my $disk, '<:raw', shift or die $!;
local $/;
my $img = <$disk>;
my $fat = substr($img,512,4608);
die 'FAT mismatch' unless $fat eq substr($img,5120,4608);
my (%used,%files);
for my $i (0..223) {
    my ($name,$c,$size) = unpack 'a11x15vV', substr($img,19*512+32*$i,32);
    last if $name =~ /^\0/;
    next if $name =~ /^\xe5/;
    die "duplicate $name" if exists $files{$name};
    my $data='';
    while (length $data < $size) {
        die "bad link $c" if $c < 2 || $c > 1424 || $used{$c}++;
        $data .= substr($img,33*512+1024*($c-2),1024);
        my $w = unpack 'v', substr($fat,int($c*3/2),2);
        $c = ($c & 1) ? $w >> 4 : $w & 4095;
    }
    die "bad end $name" if $size && $c < 4088;
    $files{$name} = substr($data,0,$size);
    print "$name $size bytes\n";
}
die 'lost source' unless $files{'PROOF   Z80'} eq " org 100h\r\n ld e,41h\r\n ld c,2\r\n call 5\r\n ret\r\n\032";
die 'bad copy' unless $files{'SAVED   TXT'} eq $files{'PROOF   Z80'};
die 'bad translation' unless $files{'PROOF   ASM'} =~ /MOV\s+DL,41H\s+MOV\s+CL,2\s+CALL\s+5\s+RET/i;
die 'missing listing' unless length $files{'PROOF   PRN'};
# The near CALL at 0104h must reach the PSP entry at 0005h.
die 'bad binary' unless unpack('H*',$files{'PROOF   COM'}) eq 'b241b102e8fefec3';
print "PASS: guest edit, translate, assemble, convert, execute, copy, cold reboot, reopen, execute, FAT mirrors and chains\n";
EOF
