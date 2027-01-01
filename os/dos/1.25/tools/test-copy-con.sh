#!/bin/bash
# COPY CON typed at the guest keyboard, ended with Ctrl-Z. Run from
# os/dos/1.25 after sh build.sh; an optional argument names the image.
#
# Each line is stored with CR LF. A line that starts with Ctrl-Z ends
# input and contributes that byte (READCON in MSDOS.ASM). The saved
# bytes are compared on the host after QEMU has exited.
set -eu
cd "$(dirname "$0")/.."
image=${1:-build/dos125.img}
[[ -f $image ]] || { echo "error: $image missing; run sh build.sh first" >&2; exit 1; }
mkdir -p build/copy-con-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/$image:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-con-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
. /tools/tests/copy-lib.sh
rm -f ./*.img ./*.exp transcript.txt failures.txt feeder-failed

cp /source.img test.img
printf 'kept\r\n' >keep.exp
fat test.img put KEEP.TXT keep.exp

long1=the-first-long-line-of-forty-characters
long2=the-second-long-line-crosses-64-bytes
printf 'Hello World\r\n\r\nac 123\r\n%s\r\n%s\r\n\032' "$long1" "$long2" >plain.exp
printf 'one\r\n\032' >one.exp
printf 'two\r\n' >nomark.exp
printf '\032' >empty.exp
printf 'ab\032cd\r\n\032' >mid.exp
printf 'ab\032' >chop.exp
printf 'kept\r\nmore\r\n\032' >join.exp

# console COMMAND COUNT LINE...: run a COPY that reads the keyboard,
# type the lines and a final Ctrl-Z line, then check echo and report.
console() {
    local cmd=$1 count=$2 line shown=()
    shift 2
    type_keys "$cmd"; enter
    wait_screen "input for $cmd" '$0 == ENVIRON["CMD"] {f=1} END {exit !f}' "A:$cmd"
    for line in "$@"; do
        type_keys "$line"; enter
        shown+=("${line//$'\x1a'/^Z}")
    done
    type_keys $'\x1a'; enter
    wait_prompt_after "$cmd"
    expect_output "$cmd" "${shown[@]}" '^Z' "$(printf '%9d File(s) copied' "$count")"
}

cases() {
    # The kernel's AH=0Ah backspace edits the buffer but leaves the
    # printable cell on screen, so this echo is not compared.
    type_keys 'copy con plain.txt'; enter
    local line
    for line in 'Hello World' '' $'ab\bc 123' "$long1" "$long2" $'\x1a'; do
        type_keys "$line"; enter
    done
    wait_prompt_after 'copy con plain.txt'
    [[ $(output_of 'copy con plain.txt' | tail -1) == '        1 File(s) copied' ]] || die 'plain.txt was not copied'
    console 'copy con /a asc.txt' 1 'one'
    console 'copy con nomark.txt /a /b' 1 'one'
    console 'copy con /a two.txt /b' 1 'two'
    console 'copy con empty.txt' 1
    console 'copy con mid.txt' 1 $'ab\x1acd'
    console 'copy con /a chop.txt' 1 $'ab\x1acd'
    console 'copy keep.txt+con join.txt' 1 'more'
    # Ctrl-C abandons the input: no destination is created or cut.
    local name
    for name in abort.txt keep.txt; do
        type_keys "copy con $name"; enter
        type_keys 'discard'; enter
        type_keys $'\x03'
        wait_screen 'Ctrl-C' 'NF {last=$0} END {exit !(last == "A:")}'
    done
    run 'dir abort.txt' 'File not found'
    console 'copy con keep2.txt' 1 'one'
    # Devices as destinations, and a successful overwrite.
    run 'copy keep.txt con' 'kept' '        1 File(s) copied'
    run 'copy keep.txt nul' '        1 File(s) copied'
    console 'copy con keep2.txt' 1 'one'
}
session test.img cases
no_failures

fat test.img check || die 'test.img is inconsistent'
same_file test.img PLAIN.TXT plain.exp
same_file test.img ASC.TXT one.exp
same_file test.img NOMARK.TXT one.exp
same_file test.img TWO.TXT nomark.exp
same_file test.img EMPTY.TXT empty.exp
same_file test.img MID.TXT mid.exp
same_file test.img CHOP.TXT chop.exp
same_file test.img JOIN.TXT join.exp
same_file test.img KEEP2.TXT one.exp
same_file test.img KEEP.TXT keep.exp
absent test.img ABORT.TXT
echo 'PASS: COPY CON saved the typed bytes exactly'
EOF
