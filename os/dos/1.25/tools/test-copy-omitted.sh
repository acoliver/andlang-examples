#!/bin/bash
# Durable QEMU regression for COPY with an omitted destination,
# wildcard-to-fixed-name copies, and wildcard '+' lists in the
# standalone AndLang COMMAND.COM. Run from os/dos/1.25.
#
# Builds a temporary copy of build/dos125.img, injects the
# wildcard fixtures (tools/tests/inject-copy-wild.sh: ALPHA.TXT
# "ALPHA" at cluster 80, BETA.TXT "BETA" at cluster 82), boots
# the copy writable, and drives the shell with sendkey. The
# original image is opened read-only and never modified. The
# screen is captured after every command and that command's
# whole output is compared.
#
# Cases (reference COMMAND.ASM GETDEST/BUILDNAME):
#   1. COPY ALPHA.TXT: the omitted destination is the source
#      itself: refused, "0 File(s) copied".
#   2. COPY *.TXT FIXED.TXT: every match concatenates into
#      FIXED.TXT, "ALPHABETA\x1a" (ASCII implied).
#   3. The same again: FIXED.TXT is now a later match of its own
#      concatenation (CHECKREAD): "Content of destination lost
#      before copy", same bytes.
#   4. COPY ALPHA.TXT+BETA.TXT: appends BETA to ALPHA.
#   5. COPY *.TXT+ALPHA.TXT C*.TXT: one destination per match,
#      '?' substituted by position, so FIXED gives CIXED.
#   6. COPY *.TXT: each of the six matches refuses itself
#      (see the differences below).
#   7. COPY CE*.TXT+BETA.TXT: the omitted destination is each
#      match; BETA appends at CETA's logical EOF (its Ctrl-Z).
#   8. COPY ?ETA.TXT BETA.TXT: the first match is the fixed
#      destination, so CETA is appended to BETA, nothing lost.
#   9. COPY ALPHA.TXT+NONE.TXT: a missing source in an append
#      leaves ALPHA untouched (the reference skips the source and
#      reports one copy).
#
# Known differences from COMMAND.ASM, expected here as the shell
# behaves today: a literal '+' list counts every source where the
# reference counts destinations; COPY *.TXT refuses each match
# and prints no count, where the reference stops at the first and
# prints "0 File(s) copied"; wildcard matches are collected before
# copying, where the reference also finds files the COPY creates;
# and the reference lists each source name when there are several
# destinations (cases 5 and 7), which the shell does not.
set -eu

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/copy-omitted-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-omitted-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
rm -f poll-*.bin screen.bin screen.txt monitor.log test.img
bash /tools/tests/inject-copy-wild.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

{
    wait_for_screen() {
        local text=$1 label=$2 attempt
        for attempt in {1..40}; do
            echo "pmemsave 0xb8000 4000 $label-$attempt.bin"
            sleep .3
            if [[ -s $label-$attempt.bin ]] && od -An -v -tu1 "$label-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q "$text"; then
                return 0
            fi
        done
        echo "$label prompt did not appear" >&2
        return 1
    }
    wait_for_screen 'Enter new date:' date
    echo 'sendkey ret'
    wait_for_screen 'Enter new time:' time
    echo 'sendkey ret'
    wait_for_screen 'A:' prompt
    run_case() {
        local number=$1 command=$2 i char key
        for ((i = 0; i < ${#command}; i++)); do
            char=${command:i:1}
            case $char in
                ' ') key=spc ;;
                .) key=dot ;;
                '*') key=shift-8 ;;
                '+') key=shift-equal ;;
                '?') key=shift-slash ;;
                *) key=$char ;;
            esac
            echo "sendkey $key"; sleep .35
        done
        echo 'sendkey ret'
        sleep 2
        echo "pmemsave 0xb8000 4000 case-$number.bin"
        echo "pmemsave 0xb8000 2 flush-$number.bin"
        sleep 3
    }
    run_case 1 'copy alpha.txt'
    run_case 2 'copy *.txt fixed.txt'
    run_case 3 'copy *.txt fixed.txt'
    run_case 4 'copy alpha.txt+beta.txt'
    run_case 5 'copy *.txt+alpha.txt c*.txt'
    run_case 6 'copy *.txt'
    run_case 6b 'dir beta.txt'
    run_case 7 'copy ce*.txt+beta.txt'
    run_case 8 'copy ?eta.txt beta.txt'
    run_case 9 'copy alpha.txt+none.txt'
    echo quit
} | timeout 240 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log

# The whole output of one command: the lines after its echo (the
# last one, as a command can repeat) through the next prompt.
check_case() {
    local number=$1 command=$2 got want
    shift 2
    od -An -v -tu1 "case-$number.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >"case-$number.txt"
    got=$(awk -v echo_line="A:$command" '$0 == echo_line {seen=1; out=""; next} seen {out = out $0 "\n"} END {printf "%s", out}' "case-$number.txt")
    want=$(printf '%s\n' "$@" 'A:')
    echo "== case $number: $command"
    echo "$got"
    [[ $got == "$want" ]] || { echo "case $number ($command): expected:" >&2; echo "$want" >&2; cat "case-$number.txt" >&2; exit 1; }
}

self='File cannot be copied onto itself'
check_case 1 'copy alpha.txt' "$self" '        0 File(s) copied'
check_case 2 'copy *.txt fixed.txt' '        1 File(s) copied'
check_case 3 'copy *.txt fixed.txt' 'Content of destination lost before copy' '        1 File(s) copied'
check_case 4 'copy alpha.txt+beta.txt' '        1 File(s) copied'
check_case 5 'copy *.txt+alpha.txt c*.txt' 'ALPHA    TXT' 'BETA     TXT' 'FIXED    TXT' '        3 File(s) copied'
check_case 6 'copy *.txt' 'ALPHA    TXT' "$self" '        0 File(s) copied'
check_case 6b 'dir beta.txt' 'BETA     TXT        4' '        1 File(s)'
check_case 7 'copy ce*.txt+beta.txt' 'CETA     TXT' '        1 File(s) copied'
check_case 8 'copy ?eta.txt beta.txt' '        1 File(s) copied'
check_case 9 'copy alpha.txt+none.txt' '        0 File(s) copied'

entry_off() {
    local name=$1 i
    for i in $(seq 0 223); do
        local off=$((19*512 + i*32))
        if [[ $(dd if=test.img bs=1 skip=$off count=11 status=none) == "$name" ]]; then
            echo $off
            return 0
        fi
    done
    echo "no directory entry for $name" >&2
    return 1
}
cluster_of() { od -An -tu2 -j$(( $1 + 26 )) -N2 test.img | tr -d ' '; }
size_of() { od -An -tu4 -j$(( $1 + 28 )) -N4 test.img | tr -d ' '; }
file_bytes() {
    local entry=$1 n=$2 clus
    clus=$(cluster_of "$entry")
    dd if=test.img bs=1 skip=$(((33 + (clus - 2) * 2) * 512)) count="$n" status=none
}
check_file() {
    local name=$1 expect_hex=$2 expect_size=$3 entry got_size got
    entry=$(entry_off "$name") || exit 1
    got_size=$(size_of "$entry")
    [[ $got_size -eq $expect_size ]] || { echo "$name: size $got_size, expected $expect_size" >&2; exit 1; }
    got=$(file_bytes "$entry" "$expect_size" | od -An -v -tu1 | awk '{for (i=1; i<=NF; i++) {printf "%s%d", sep, $i; sep=" "}} END {print ""}')
    [[ $got == "$expect_hex" ]] || { echo "$name: bytes [$got], expected [$expect_hex]" >&2; exit 1; }
}

alpha='65 76 80 72 65'
beta='66 69 84 65'
both="$alpha $beta"
# Cases 2 and 3: every match once, one trailing Ctrl-Z.
check_file 'FIXED   TXT' "$both 26" 10
# Case 4, unchanged by case 9.
check_file 'ALPHA   TXT' "$both 26" 10
# Case 5: each match plus ALPHA.TXT as case 4 left it, each
# source cut at its Ctrl-Z. CLPHA also proves ALPHA's content.
check_file 'CLPHA   TXT' "$both $both 26" 19
check_file 'CIXED   TXT' "$both $both 26" 19
# Cases 5 and 7: no Ctrl-Z is left in the middle of CETA.
check_file 'CETA    TXT' "$beta $both $beta 26" 18
# Case 8.
check_file 'BETA    TXT' "$beta $beta $both $beta 26" 22

echo 'PASS: omitted destination (self-refusal, plain and wildcard append), wildcard to fixed name (lost and appended destination), wildcard + list substitution'
EOF
