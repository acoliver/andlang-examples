#!/bin/bash
# Compare wildcard COPY under COMMAND built from Microsoft's source and under
# the AndLang COMMAND, on the same kernel, when the command's own output
# matches the source pattern and when the root has more than 224 entries.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
[[ -n ${SKIP_BUILD:-} ]] || sh build.sh
bash tools/build-reference-command.sh
if [[ -z "${ANDLANG:-}" ]]; then
    ANDLANG=andlang
    [[ ! -x "$root/andlang/target/debug/andlang" ]] || ANDLANG=$root/andlang/target/debug/andlang
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$PWD/build/andlang-cache}
out=$PWD/build/copy-live
rm -rf "$out"
mkdir -p "$out"
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/port.img" build/command/COMMAND.COM
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/reference.img" build/reference/COMMAND.COM

docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$out:/results" \
    -w /results qemutest:x86 bash -euo pipefail <<'EOF'
. /tools/tests/copy-lib.sh
disk() { perl /tools/tests/fatdisk.pl "$@"; }
add() { printf '%s' "$3" >data.bin; disk add "$1" "$2" data.bin; }
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=512 -DMEDIA=0xF0 \
    -o blank.img /tools/tests/blankfat.asm

# New names land after the sources, so the search finds them.
cp blank.img found.img
for name in ALPHA BETA GAMMA; do add found.img $name.TXT "$name"; done
# The first copy replaces a file that is also a later source.
cp blank.img replaced.img
for name in AX BX CX DX; do add replaced.img $name.TXT "$name data"; done
# The new name takes a free slot before the sources.
cp blank.img before.img
for name in OLD ALPHA BETA; do add before.img $name.TXT "$name"; done
disk del before.img OLD.TXT
# With '+', a file that names itself is appended to.
cp blank.img append.img
for name in ONE TWO; do add append.img $name.TXT "$name"; done
add append.img X.DAT extra
cp append.img binary.img
cp blank.img many.img
for ((n = 100; n < 340; n++)); do add many.img P$n.TXT $n; done

declare -A command=(
    [found]='copy b:*.txt b:c*.txt'
    [replaced]='copy b:?x.txt b:c*.txt'
    [before]='copy b:*.txt b:c*.txt'
    [append]='copy b:*.txt+b:x.dat b:c*.txt'
    [binary]='copy b:*.txt/b+b:x.dat b:c*.txt'
    [many]='copy b:*.txt b:*.bak'
)
cases='found replaced before append binary many'
only() {
    type_keys "${command[$case]}"; enter
    WAIT_POLLS=900 wait_text 'File(s) copied'
    wait_screen prompt 'NF {last=$0} END {exit !(last == "A:")}'
    cp screen.txt "$tag-$case.screen"
}
for case in $cases; do
    for tag in reference port; do
        cp "$tag.img" boot.img
        cp "$case.img" "$tag-$case.img"
        export QEMU_EXTRA="-drive file=$tag-$case.img,if=floppy,index=1,format=raw"
        session boot.img only
        disk fats "$tag-$case.img"
        disk list "$tag-$case.img" >"$tag-$case.list"
        sed -n '/^A:copy/,$p' "$tag-$case.screen" >"$tag-$case.out"
        [[ -s $tag-$case.out ]] || cp "$tag-$case.screen" "$tag-$case.out"
    done
done
bad=0
for case in $cases; do
    echo "== ${command[$case]} ($case)"
    tail -n 12 "reference-$case.out"
    diff -u "reference-$case.out" "port-$case.out" || bad=$((bad + 1))
    diff -u "reference-$case.list" "port-$case.list" || bad=$((bad + 1))
done
[[ $(grep -c ' P[0-9]*  *BAK ' reference-many.list) -eq 240 ]] || die 'the reference did not copy all 240 files'
[[ $bad -eq 0 ]] || die "$bad COPY results differ"
echo 'PASS: wildcard COPY matches COMMAND.ASM when its output matches the source pattern and with 240 sources'
EOF
