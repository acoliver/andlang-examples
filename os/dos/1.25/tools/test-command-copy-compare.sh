#!/bin/bash
# Compare source-built COMMAND.ASM and AndLang COMMAND on the same generated kernel.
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
mkdir -p build/command-copy-compare
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/command-copy-compare/andlang-base.img build/command/COMMAND.COM
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/command-copy-compare/reference-base.img build/reference/COMMAND.COM

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/command-copy-compare/andlang-base.img:/andlang-base.img:ro" \
    -v "$PWD/build/command-copy-compare/reference-base.img:/reference-base.img:ro" \
    -v "$PWD/tools/tests:/tests:ro" \
    -v "$PWD/build/command-copy-compare:/results" -w /results qemutest:x86 bash -euo pipefail <<'EOF'
rm -f andlang.img reference.img *.bin *.txt *.log
bash /tests/inject-copy-wild.sh /andlang-base.img andlang.img
bash /tests/inject-copy-wild.sh /reference-base.img reference.img

run_shell() {
    local disk=$1 tag=$2
    {
        wait_screen() {
            local text=$1 label=$2 context=${3:-} attempt
            for attempt in {1..40}; do
                echo "pmemsave 0xb8000 4000 $tag-$label-$attempt.bin"
                sleep .3
                if [[ -s $tag-$label-$attempt.bin ]]; then
                    od -An -v -tu1 "$tag-$label-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' >"$tag-$label-$attempt.txt"
                    if grep -F "$text" "$tag-$label-$attempt.txt" >/dev/null && { [[ -z $context ]] || grep -Fi "$context" "$tag-$label-$attempt.txt" >/dev/null; }; then return 0; fi
                fi
            done
            echo "missing $label output for $tag" >&2
            return 1
        }
        wait_screen 'Enter new date:' date
        echo 'sendkey ret'
        wait_screen 'Enter new time:' time
        echo 'sendkey ret'
        if [[ $tag == reference ]]; then wait_screen 'A:' prompt; else wait_screen 'A>' prompt; fi
        send_line() { for key in "$@"; do echo "sendkey $key"; sleep .12; done; }
        send_line c o p y spc a l p h a dot t x t spc l i t e r a l dot b a k ret
        wait_screen '1 File(s) copied' literal literal.bak
        send_line c o p y spc a l p h a dot t x t shift-equal a l p h a dot t x t spc r e p e a t dot t x t ret
        wait_screen '1 File(s) copied' repeated repeat.txt
        send_line c o p y spc b shift-8 dot t x t spc c shift-8 dot b a k ret
        wait_screen '1 File(s) copied' wildcard 'c*.bak'
        send_line c o p y spc g o n e dot t x t spc g o n e dot b a k ret
        wait_screen '0 File(s) copied' missing gone.bak
        echo stop
        echo "pmemsave 0xb8000 4000 $tag-screen.bin"
        echo quit
    } | timeout 90 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
        -drive "file=$disk,if=floppy,format=raw" -monitor stdio >"$tag-monitor.log"
    od -An -v -tu1 "$tag-screen.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$tag-screen.txt"
}
run_shell andlang.img andlang
run_shell reference.img reference

messages() { grep -E 'File not found|File cannot be copied onto itself|[0-9]+ File\(s\) copied' "$1" | sed -E 's/^A[>:]//; s/^ +//' ; }
messages andlang-screen.txt >andlang-messages.txt
messages reference-screen.txt >reference-messages.txt
diff -u reference-messages.txt andlang-messages.txt
[[ $(grep -c '^1 File(s) copied$' reference-messages.txt) -eq 3 ]]
[[ $(grep -c '^0 File(s) copied$' reference-messages.txt) -eq 1 ]]
[[ $(grep -c '^File not found$' reference-messages.txt) -eq 0 ]]

entry_off() {
    local image=$1 name=$2 i off
    for i in $(seq 0 15); do
        off=$((19*512+i*32))
        if [[ $(dd if="$image" bs=1 skip=$off count=11 status=none) == "$name" ]]; then echo "$off"; return; fi
    done
    echo "missing $name in $image" >&2
    return 1
}
size_of() { od -An -tu4 -j$(( $2 + 28 )) -N4 "$1" | tr -d ' '; }
cluster_of() { od -An -tu2 -j$(( $2 + 26 )) -N2 "$1" | tr -d ' '; }
check_file() {
    local image=$1 name=$2 expected=$3 off size cluster sector
    off=$(entry_off "$image" "$name")
    size=$(size_of "$image" "$off")
    cluster=$(cluster_of "$image" "$off")
    [[ $size == "$(wc -c <"$expected" | tr -d ' ')" ]] || { echo "$name size differs in $image" >&2; exit 1; }
    sector=$((33+(cluster-2)*2))
    dd if="$image" bs=1 skip=$((sector * 512)) count="$size" status=none | cmp -n "$size" - "$expected"
}
printf 'ALPHA' >literal.expected
printf 'ALPHAALPHA\032' >repeat.expected
printf 'BETA' >wildcard.expected
for image in andlang.img reference.img; do
    check_file "$image" 'LITERAL BAK' literal.expected
    check_file "$image" 'REPEAT  TXT' repeat.expected
    check_file "$image" 'CETA    BAK' wildcard.expected
done
printf 'PASS: pinned-source COMMAND.ASM and AndLang COMMAND matched COPY messages and destination bytes on separate copies of the same generated AndLang-kernel disk\n'
EOF
