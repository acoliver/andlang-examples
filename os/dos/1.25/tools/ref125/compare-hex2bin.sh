#!/bin/bash
# Run HEX2BIN assembled from Microsoft's HEX2BIN.ASM and the AndLang HEX2BIN on
# the same kernel and inputs, then compare every screen and every output file.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(cd ../../../.. && pwd)
ref_source=${DOS125_SRC:-$root/msdos-ref/v1.25/source}
[[ $(shasum -a 256 "$ref_source/HEX2BIN.ASM" | awk '{print $1}') == 144ac376228304922e4f0db3197c757627b6a63edad038116b0002e82ae75b5f ]]
[[ -n ${SKIP_BUILD:-} ]] || sh build.sh
bash hex2bin/build.sh
if [[ -z "${ANDLANG:-}" ]]; then
    ANDLANG=andlang
    [[ ! -x "$root/andlang/target/debug/andlang" ]] || ANDLANG=$root/andlang/target/debug/andlang
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$PWD/build/andlang-cache}
out=$PWD/build/compare-hex2bin
rm -rf "$out"
mkdir -p "$out"
perl tools/ref125/trans2nasm.pl "$ref_source/HEX2BIN.ASM" >"$out/original.nasm"
# The original's stack lies inside the segment it converts into, near F800h,
# so output that reaches it holds stack bytes. Move only the stack, to just
# below that segment, and compare with that. The unchanged program runs too.
awk '$0 == "L_START:" {print "times 512 db 0"} {print} $0 == "L_HEX2BIN:" {print "mov sp,L_START"}' \
    "$out/original.nasm" >"$out/reference.nasm"
[[ $(diff "$out/original.nasm" "$out/reference.nasm" | grep -c '^>') -eq 2 ]]
docker run --rm --platform linux/amd64 -v "$out:/w" -w /w qemutest:x86 sh -ec '
    for f in original reference; do nasm -f bin -w-all -o $f.com $f.nasm; done'
cp build/hex2bin/HEX2BIN.COM "$out/port.com"
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/boot.img" build/command/COMMAND.COM

docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$out:/results" \
    -e TAGS -w /results qemutest:x86 bash -euo pipefail <<'EOF'
. /tools/tests/copy-lib.sh
disk() { perl /tools/tests/fatdisk.pl "$@"; }
blank() { # image, root entries
    nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT="$2" -DMEDIA=0xF0 \
        -o "$1" /tools/tests/blankfat.asm
}
blank main.img 512
blank full.img 16
cases=0
page() { printf 'REM PAGE %d\r\nPAUSE\r\n' $((cases / 5)) >>RUN.BAT; }
# Counted from the file, because hex runs in a subshell at the end of a pipe.
case_line() { # command tail
    printf 'HEX2BIN %s\r\n' "$1" >>RUN.BAT
    cases=$(grep -c '^HEX2BIN' RUN.BAT)
    ((cases % 5)) || page
}
# One data record; the checksum is right unless a third argument replaces it.
rec() { perl -e '($a,$d,$s)=@ARGV; $h=sprintf("%02X%04X00%s",length($d)/2,hex $a,$d);
    $t=0; $t+=hex for $h=~/../g; printf ":%s%s\r\n",$h,$s//sprintf("%02X",-$t&255)' "$@"; }
end() { printf ':00000001FF\r\n'; }
# run of records of 16 bytes: first address, last address
span() { perl -e '($a,$e)=map hex,@ARGV; while($a<=$e){$n=$e-$a+1;$n=16 if $n>16;
    @b=map{(($a+$_)*7+(($a+$_)>>8))&255}0..$n-1; $h=sprintf("%02X%04X00",$n,$a).join("",map{sprintf "%02X",$_}@b);
    $t=0; $t+=hex for $h=~/../g; printf ":%s%02X\r\n",$h,-$t&255; $a+=$n}' "$@"; }
hex() { # name, arguments after the name; the file is on stdin
    cat >"$1.HEX"
    disk add main.img "$1.HEX" "$1.HEX"
    case_line "B:$1${2:+ $2}"
}
: >RUN.BAT
# Load adjustment.
n=0
for arg in '' +0010 0010 -0010 -200 + - G 1G2 100 ffff 12345 12345678 -12345678 \
    00000000.1 10.20 OUT.COM OUT ABC.COM B:20 '0010 0020' ',0030' =40; do
    n=$((n + 1))
    { rec 0100 0102; rec 0104 AABB; end; } | hex "ADJ$n" "$arg"
done
# Record contents.
{ rec 0100 0102 00; rec 0103 03; end; } | hex SUM
{ rec 0100 0102; printf ':02010402AABB96\r\n'; end; } | hex TYPE
{ echo 'junk 12'; rec 0100 0102; printf 'more:'; rec 0102 03; end; } | hex JUNK
{ rec 0100 0102; rec 0180 05; rec 0110 0304; end; } | hex ORDER
{ rec 0100 0102; rec 0100 09; end; } | hex TWICE
{ rec 0100 0102; end; rec 0102 03; } | hex AFTER
{ rec 0100 0102; printf '\032'; rec 0102 03; } | hex CTRLZ
{ rec 0100 0102; printf ':0401020003\032'; } | hex MIDZ
rec 0100 0102 | hex NOEND
hex EMPTY </dev/null
end | hex ONLYEND
{ rec 0100 0102; printf ':0G0102000304\r\n'; end; } | hex BADLEN
{ rec 0100 0102; printf ':0201X2000304\r\n'; end; } | hex BADADDR
{ rec 0100 0102; printf ':020102Z00304\r\n'; end; } | hex BADTYPE
{ rec 0100 0102; printf ':03010200030/05\r\n'; end; } | hex BADDATA
{ rec 0100 0102; printf ':020102000a0B\r\n'; end; } | hex LOWER
{ rec 0100 0102; printf ':03010200 30405\r\n'; end; } | hex SPACE
{ rec 0100 0102; printf ':02FFF0Q00304\r\n'; end; } | hex ORDERR 0
# Input that ends on and around a record of the input buffer.
for len in 1023 1024 1025 2048; do
    { rec 0100 0102; end; } >tail
    { head -c $((len - $(wc -c <tail))) /dev/zero | tr '\0' ' '; cat tail; } | hex "I$len"
done
# Output positions.
{ span 0100 08FF; end; } | hex LONG
{ rec 80FE 01020304; end; } | hex P32766
{ rec 8100 0102; rec 9000 03; end; } | hex P36608
{ rec 0000 0102; end; } | hex WRAP
{ rec 00FF 01; end; } | hex WRAP1
{ rec FFEF 01; end; } | hex LAST 0
{ rec FFEE 010203; end; } | hex PAST 0
{ rec 0100 01; rec FFF0 02; end; } | hex OUT0 0
{ rec 0100 01; rec 00F2 02; end; } | hex OUT1
{ rec 0100 01; rec 0000 02; end; } | hex OUTNEG -0001
{ rec FFFF 0102; end; } | hex TOP +0001
{ span 0100 FFFF; end; } | hex ALL
# Names.
{ rec 0100 0102; end; } >NAME.TXT
disk add main.img NAME.TXT NAME.TXT
case_line B:NAME.TXT
case_line B:NAME
case_line ''
case_line B:
case_line B:NONE
head -c 3000 /dev/zero | tr '\0' x >OLD.COM
disk add main.img OLD.COM OLD.COM
{ rec 0100 0102; end; } | hex OLD
{ rec 0100 0304; end; } >SELF.COM
disk add main.img SELF.COM SELF.COM
case_line B:SELF.COM
case_line 'B:AD?1'
case_line 'B:*'
while ((cases % 5)); do case_line B:NONE; done
pages=$((cases / 5))
[[ $(grep -c '^PAUSE' RUN.BAT) -eq $pages ]]
disk add main.img RUN.BAT RUN.BAT
mv RUN.BAT MAIN.BAT

# A full directory, and a disk with 3 KB free for an existing output.
cases=0
: >RUN.BAT
case_line B:DIR
case_line B:BIG
while ((cases % 5)); do case_line B:NONE; done
{ rec 0100 0102; end; } >DIR.HEX
{ rec 0100 01; rec 2100 02; end; } >BIG.HEX
printf old >BIG.COM
for f in RUN.BAT DIR.HEX BIG.HEX BIG.COM; do disk add full.img $f $f; done
for i in {1..11}; do disk add full.img EMPTY$i BIG.COM; done
free() { perl -e 'local $/; $_=<>; @f=unpack "x512 C4608"; for(2..2831+15){$w=$f[int(3*$_/2)]|$f[int(3*$_/2)+1]<<8;
    $n++ unless $_%2?$w>>4:$w&4095} print $n' "$1"; }
head -c $((($(free full.img) - 20) * 512)) /dev/zero >FILLER
disk add full.img FILLER FILLER

convert() {
    local p
    type_keys b:run; enter
    for ((p = 1; p <= count; p++)); do
        WAIT_POLLS=900 wait_screen "page $p" \
            '$0 == "A:REM PAGE " ENVIRON["CMD"] {f=1} NF {last=$0} END {exit !(f && last ~ /^Strike a key/)}' "$p"
        { echo "-- page $p"; grep -v '^Current time is' screen.txt; } >>"$tag-$set.screens"
        enter
    done
    wait_screen prompt 'NF {last=$0} END {exit !(last == "A:")}'
}
tags=${TAGS:-original reference port}
for set in main full; do
    count=1
    [[ $set != main ]] || count=$pages
    for tag in $tags; do
        cp boot.img "$tag.img"
        fat "$tag.img" put HEX2BIN.COM "$tag.com"
        cp "$set.img" "$tag-$set.img"
        export QEMU_EXTRA="-drive file=$tag-$set.img,if=floppy,index=1,format=raw"
        rm -f feeder-failed
        SESSION_TIMEOUT=1800 session "$tag.img" convert
        disk fats "$tag-$set.img"
        disk list "$tag-$set.img" | grep -v FILLER >"$tag-$set.list"
    done
done
bad=0
for set in main full; do
    diff -u "reference-$set.screens" "port-$set.screens" || bad=1
    diff -u "reference-$set.list" "port-$set.list" | cut -c1-160 || bad=1
done
[[ $bad -eq 0 ]] || die 'HEX2BIN output differs'
# Outside its own stack the unchanged program must agree as well.
diff original-main.screens reference-main.screens
differ=$(diff original-main.list reference-main.list | awk '/^>/ {print $3}' | tr '\n' ' ') || true
echo "Output that reaches the original's own stack: ${differ:-none}"
echo "PASS: HEX2BIN gives the same screens and files as HEX2BIN.ASM for $((pages * 5)) commands"
EOF
