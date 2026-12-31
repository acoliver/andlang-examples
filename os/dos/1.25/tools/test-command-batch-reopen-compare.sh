#!/bin/bash
# Compare pinned COMMAND and the port when a running batch file is replaced.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
ref_source=$root/msdos-ref/v1.25/source
[[ $(git -C "$ref_source" rev-parse HEAD) == 2d04cacc5322951f187bb17e017c12920ac8ebe2 ]]
[[ $(shasum -a 256 "$ref_source/COMMAND.ASM" | awk '{print $1}') == 9f72c977dc3a3f8d34b0ea51d91617de72a3266a5cbe9661ba86c0fc68243617 ]]
sh build.sh
bash tools/build-reference-command.sh
if [[ -z "${ANDLANG:-}" ]]; then
    ANDLANG=andlang
    [[ ! -x "$root/andlang/target/debug/andlang" ]] || ANDLANG=$root/andlang/target/debug/andlang
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-/tmp/andlang-cache}
mkdir -p build/batch-reopen-compare
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/batch-reopen-compare/port-base.img build/command/COMMAND.COM
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/batch-reopen-compare/ref-base.img build/reference/COMMAND.COM

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/batch-reopen-compare:/results" -w /results qemutest:x86 bash -euo pipefail <<'EOF'
make_media() {
    local base=$1 image=$2
    cp "$base" "$image"
    local ent=$((19*512 + 3*32)) cluster
    [[ $(dd if="$image" bs=1 skip="$ent" count=11 status=none) == 'STARTUP BAT' ]]
    cluster=$(od -An -tu2 -j$((ent+26)) -N2 "$image" | tr -d ' ')
    printf 'REOPEN  BAT' | dd of="$image" bs=1 seek="$ent" conv=notrunc status=none

    local filler replacement original size hex i
    for i in {1..6}; do filler+=$'REM 12345678901234567890\r\n'; done
    replacement=$'COPY REPL.BAT REOPEN.BAT\r\n'"$filler"$'DIR %1  \r\n'
    original=$'COPY REPL.BAT REOPEN.BAT\r\n'"$filler"$'DIR OLD \r\n'
    [[ ${#replacement} -eq ${#original} ]]
    printf '%s' "$original" | dd of="$image" bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none

    # REPL.BAT occupies cluster 80 in the generated test image.
    printf '\xff\x0f' | dd of="$image" bs=1 seek=$((512+120)) conv=notrunc status=none
    printf '\xff\x0f' | dd of="$image" bs=1 seek=$((5120+120)) conv=notrunc status=none
    printf 'REPL    BAT\x20' | dd of="$image" bs=1 seek=$((19*512+160)) conv=notrunc status=none
    printf '\0%.0s' {1..14} | dd of="$image" bs=1 seek=$((19*512+172)) conv=notrunc status=none
    printf '\x50\x00' | dd of="$image" bs=1 seek=$((19*512+186)) conv=notrunc status=none
    size=${#replacement}
    printf '%08x' "$size" >size.hex
    hex=$(cat size.hex)
    printf '%b' "\\x${hex:6:2}\\x${hex:4:2}\\x${hex:2:2}\\x${hex:0:2}" | dd of="$image" bs=1 seek=$((19*512+188)) conv=notrunc status=none
    printf '%s' "$replacement" | dd of="$image" bs=512 seek=189 conv=notrunc status=none
}

make_media port-base.img port.img
make_media ref-base.img ref.img
make_delete_media() {
    local base=$1 image=$2 ent=$((19*512 + 3*32)) cluster
    cp "$base" "$image"
    cluster=$(od -An -tu2 -j$((ent+26)) -N2 "$image" | tr -d ' ')
    printf 'REOPEN  BAT' | dd of="$image" bs=1 seek="$ent" conv=notrunc status=none
    printf 'DEL REOPEN.BAT
DIR HELLO
' | dd of="$image" bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none
    printf '\\x1b\\x00\\x00\\x00' | dd of="$image" bs=1 seek=$((ent+28)) conv=notrunc status=none
}
make_delete_media port-base.img port-delete.img
make_delete_media ref-base.img ref-delete.img
run_case() {
    local tag=$1 image=$2 command=${3:-'r e o p e n spc h e l l o ret'}
    {
        sleep 4
        echo 'sendkey ret'; sleep .2; echo 'sendkey ret'; sleep .2
        for key in $command; do echo "sendkey $key"; sleep .15; done
        if [[ $tag == *-delete ]]; then
            sleep 1
            echo "pmemsave 0xb8000 4000 $tag-prompt.bin"
            sleep .3
            echo 'sendkey x'
            sleep 1
        fi
        for n in {1..35}; do
            echo "pmemsave 0xb8000 4000 $tag-$n.bin"; sleep .3
            if [[ -s $tag-$n.bin ]]; then
                od -An -v -tu1 "$tag-$n.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$tag-$n.txt"
                grep -Fxq 'A>' "$tag-$n.txt" && grep -Fxq 'HELLO.COM 8' "$tag-$n.txt" && break
            fi
        done
        echo stop; echo "pmemsave 0xb8000 4000 $tag-final.bin"; echo quit
    } | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
        -drive "file=$image,if=floppy,format=raw,snapshot=on" -monitor stdio >"$tag-monitor.log"
    od -An -v -tu1 "$tag-final.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$tag-screen.txt"
    if [[ -f $tag-prompt.bin ]]; then
        od -An -v -tu1 "$tag-prompt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$tag-prompt.txt"
    fi
}
run_case port port.img
run_case reference ref.img
run_case port-delete port-delete.img 'r e o p e n ret x'
run_case reference-delete ref-delete.img 'r e o p e n ret x'
printf '%s\n' '--- port observed batch output ---'
grep -E '^A>(reopen|COPY|DIR)|HELLO.COM|File not found|A>$' port-screen.txt || true
printf '%s\n' '--- reference observed batch output ---'
grep -E '^A>(reopen|COPY|DIR)|HELLO[[:space:]]+COM|File not found|A>$' reference-screen.txt || true
grep -Fxq 'A>DIR hello' port-screen.txt || { echo 'port did not resume the replacement batch at DIR %1' >&2; exit 1; }
grep -Fxq 'HELLO.COM 8' port-screen.txt || { echo 'port did not substitute %1 after reopening the replaced batch' >&2; exit 1; }
grep -Fxq 'A:DIR hello' reference-screen.txt || { echo 'reference did not resume the replacement batch at DIR %1' >&2; exit 1; }
grep -Eq '^HELLO[[:space:]]+COM[[:space:]]+8$' reference-screen.txt || { echo 'reference did not substitute %1 after reopening the replaced batch' >&2; exit 1; }
grep -Fq 'Insert disk with batch file' port-delete-prompt.txt || { echo 'port omitted the deleted-batch disk prompt' >&2; exit 1; }
grep -Fq 'and strike any key when ready' port-delete-prompt.txt || { echo 'port omitted the deleted-batch key prompt' >&2; exit 1; }
grep -Fq 'Insert disk with batch file' reference-delete-prompt.txt || { echo 'reference did not prompt after deleting the running batch' >&2; exit 1; }
grep -Fq 'and strike any key when ready' reference-delete-prompt.txt || { echo 'reference deleted-batch key prompt missing' >&2; exit 1; }
echo 'PASS: both command builds resumed replacement after a cursor beyond 128 bytes and continued after deleting the running batch'
EOF
