#!/bin/bash
# Compare COPY CON under COMMAND built from Microsoft's source and under the
# AndLang COMMAND, on the same kernel, when the typed text does not fit in
# memory. A resident program types it (tools/tests/typist.asm). Screens and
# files must match, including after Ctrl-C and on a full disk.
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
out=$PWD/build/copy-con-large
rm -rf "$out"
mkdir -p "$out"
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/port.img" build/command/COMMAND.COM
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/reference.img" build/reference/COMMAND.COM

docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$out:/results" -e CASES \
    -w /results qemutest:x86 bash -euo pipefail <<'GUEST'
. /tools/tests/copy-lib.sh
disk() { perl /tools/tests/fatdisk.pl "$@"; }
add() { printf '%s' "$3" >data.bin; disk add "$1" "$2" data.bin; }
nasm -f bin -o TYPIST.COM /tools/tests/typist.asm
for tag in reference port; do fat $tag.img put TYPIST.COM TYPIST.COM; done
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=512 -DMEDIA=0xF0 \
    -o blank.img /tools/tests/blankfat.asm
add blank.img ONE.TXT one
add blank.img TWO.TXT two
# 36 KB stay free on the first, less than one part. The second has 66 KB, which
# holds the first part of the text but not the rest.
cp blank.img full.img
cp blank.img fullappend.img
head -c 1410000 /dev/zero >FILLER
disk add full.img FILLER FILLER
head -c 1379328 /dev/zero >FILLER
disk add fullappend.img FILLER FILLER

declare -A command=(
    [plain]='copy con b:big.txt'
    [ascii]='copy con/a b:big.txt'
    [exact]='copy con/a b:big.txt'
    [join]='copy b:one.txt+con+b:two.txt b:big.txt'
    [append]='copy b:one.txt+con b:one.txt'
    [fullappend]='copy b:one.txt+con b:one.txt'
    [cut]='copy con/a b:big.txt'
    [break]='copy con b:big.txt'
    [full]='copy con b:big.txt'
)
declare -A key=([exact]=x [cut]=f [break]=e)
cases=${CASES:-plain ascii exact join append cut break full fullappend}
# The text that does not go to COPY goes to the prompt, so wait until the
# screen has stopped changing at a prompt.
settle() {
    local same=0 i
    for ((i = 0; i < 3000; i++)); do
        sleep .2
        screen
        if cmp -s screen.txt last.txt && awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt; then
            same=$((same + 1))
            [[ $same -lt 20 ]] || return 0
        else
            same=0
        fi
        cp screen.txt last.txt
    done
    cat screen.txt >&2
    die "$tag $case did not return to the prompt"
}
type_case() {
    type_keys typist; enter
    wait_prompt_after typist
    type_keys "${command[$case]}"; enter
    sleep 1
    echo "sendkey ctrl-${key[$case]-t} 30"
    settle
    cp screen.txt "$tag-$case.screen"
}
for case in $cases; do
    source=blank.img
    [[ $case != full* ]] || source=$case.img
    for tag in reference port; do
        cp "$tag.img" boot.img
        cp $source "$tag-$case.img"
        export QEMU_EXTRA="-drive file=$tag-$case.img,if=floppy,index=1,format=raw"
        SESSION_TIMEOUT=900 session boot.img type_case
        disk fats "$tag-$case.img"
        disk list "$tag-$case.img" | grep -v FILLER >"$tag-$case.list"
    done
done
bad=0
for case in $cases; do
    echo "== ${command[$case]} ($case)"
    tail -n 6 "reference-$case.screen" | cut -c1-80
    cut -c1-60 "reference-$case.list"
    diff -u "reference-$case.screen" "port-$case.screen" || bad=$((bad + 1))
    [[ $case != fullappend ]] || grep -q 'Insufficient disk space' "reference-$case.screen" ||
        die 'the append did not fill the disk'
    # COMMAND.ASM deletes the file it could not append to; the port keeps it.
    [[ $case != fullappend ]] || disk list $case.img | grep -v FILLER >"reference-$case.list"
    diff -u "reference-$case.list" "port-$case.list" | cut -c1-200 || bad=$((bad + 1))
done
[[ $bad -eq 0 ]] || die "$bad COPY CON results differ"
echo "PASS: typed text larger than memory gives the same screens and files as COMMAND.ASM for: $cases"
GUEST
