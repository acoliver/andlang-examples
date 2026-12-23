#!/bin/bash
# Durable QEMU regression for COPY with an omitted destination,
# wildcard-to-fixed-name copies, and wildcard '+' lists in the
# standalone AndLang COMMAND.COM. Run from os/dos/1.25.
#
# Builds a temporary copy of build/dos125.img, injects the
# wildcard fixtures (tools/tests/inject-copy-wild.sh: ALPHA.TXT
# "ALPHA" at cluster 80, BETA.TXT "BETA" at cluster 82), boots
# the copy writable, and drives the shell with sendkey. The
# original image is opened read-only and never modified.
#
# Cases (reference COMMAND.ASM GETDEST/BUILDNAME):
#   1. COPY ALPHA.TXT  -> omitted destination is the source's
#      own name: self-copy refused, source unchanged.
#   2. COPY *.TXT FIXED.TXT -> wildcard to a fixed (unambig)
#      destination: every match concatenates into the one
#      destination in operand order (FIRSTSRC/SNGLOOP):
#      FIXED.TXT is "ALPHABETA\x1a" (ASCII implied by the
#      wildcard-to-fixed copy), "1 File(s) copied".
#   3. COPY ALPHA.TXT+BETA.TXT -> omitted destination appends
#      the second source to the first: ALPHA.TXT becomes
#      "ALPHABETA\x1a" (ASCII implied by '+'), "2 File(s) copied".
#   4. COPY *.TXT+ALPHA.TXT C*.TXT -> wildcard '+' list to an
#      ambiguous destination: one destination per first-source
#      match (MULTAPP), each holding the match plus ALPHA.TXT
#      concatenated (ASCII implied). Case 2 already created
#      FIXED.TXT, so *.TXT matches ALPHA, BETA and FIXED:
#      CLPHA.TXT is "ALPHA" + "ALPHABETA" + \x1a (11 bytes,
#      the '+' source being the ALPHA.TXT case 3 left),
#      CETA.TXT is "BETA" + "ALPHABETA" + \x1a (10 bytes),
#      CFIXED.TXT is "ALPHABETA\x1a" + "ALPHABETA" + \x1a
#      (16 bytes), "3 File(s) copied".
#   5. COPY *.TXT (omitted) -> each match self-copies: six
#      self refusals (ALPHA, BETA, FIXED, CLPHA, CETA, CFIXED),
#      nothing created.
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
    wait_for_screen 'A>' prompt
    # 1. Omitted destination, single source.
    for key in c o p y spc a l p h a dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    # 2. Wildcard to a fixed destination.
    for key in c o p y spc shift-8 dot t x t spc f i x e d dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    # 2b. Re-run the same fixed destination: the second
    # concatenation must replace the first result, not fail
    # because the destination already exists.
    for key in c o p y spc shift-8 dot t x t spc f i x e d dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    # 3. Omitted destination, '+' list.
    for key in c o p y spc a l p h a dot t x t shift-equal b e t a dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    # 4. Wildcard '+' list to a substituted destination.
    for key in c o p y spc shift-8 dot t x t shift-equal a l p h a dot t x t spc c shift-8 dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    # 5. Wildcard, omitted destination.
    for key in c o p y spc shift-8 dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 90 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

# Echoes.
grep -q '^A>copy alpha\.txt$' screen.txt || { echo 'Omitted single-source COPY echo missing' >&2; exit 1; }
grep -q '^A>copy \*\.txt fixed\.txt$' screen.txt || { echo 'Wildcard-to-fixed COPY echo missing' >&2; exit 1; }
grep -q '^A>copy alpha\.txt+beta\.txt$' screen.txt || { echo 'Omitted '+' COPY echo missing' >&2; exit 1; }
grep -q '^A>copy \*\.txt+alpha\.txt c\*\.txt$' screen.txt || { echo 'Wildcard '+' COPY echo missing' >&2; exit 1; }
# Counts and refusals. Case 2b's first-source match is
# FIXED.TXT itself, so the fixed copy refuses that match and
# still concatenates the other two. Case 4 runs after case 2
# created FIXED.TXT, so *.TXT matches ALPHA, BETA and FIXED:
# three per-match destinations. Case 5 then matches all six
# .TXT files (ALPHA, BETA, FIXED, CLPHA, CETA, CFIXED) and
# every destination resolves to itself: six refusals.
[[ $(grep -c '^File cannot be copied onto itself$' screen.txt) -eq 8 ]] || { echo 'Expected 8 self refusals (1 single omitted + 1 FIXED.TXT match in case 2b + 6 in the omitted wildcard case)' >&2; exit 1; }
[[ $(grep -c '^1 File(s) copied$' screen.txt) -eq 2 ]] || { echo 'Expected two "1 File(s) copied" (wildcard to fixed destination, twice; each concatenates to one file)' >&2; exit 1; }
[[ $(grep -c '^2 File(s) copied$' screen.txt) -eq 1 ]] || { echo 'Expected one "2 File(s) copied" (omitted '+' list)' >&2; exit 1; }
[[ $(grep -c '^3 File(s) copied$' screen.txt) -eq 1 ]] || { echo 'Expected one "3 File(s) copied" (wildcard '+' list over ALPHA, BETA and FIXED)' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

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

# 2. Fixed-name destination concatenates every match in order,
#    ASCII implied, one trailing Ctrl-Z. The repeat run
#    (case 2b) leaves the same bytes: the second copy must
#    replace the first, not leave a stale entry or fail.
check_file 'FIXED   TXT' '65 76 70 72 65 66 69 84 65 26' 10
# 3. Omitted '+' destination appended BETA to ALPHA (ASCII
#    implied by '+', one trailing Ctrl-Z).
check_file 'ALPHA   TXT' '65 76 70 72 65 66 69 84 65 26' 10
# 4. Wildcard '+' list: one destination per first-source match,
#    each holding the match plus ALPHA.TXT (ASCII implied).
#    The '+' source is the ALPHA.TXT as case 3 left it
#    ("ALPHABETA\x1a"), so ALPHA's own destination is
#    "ALPHA" + "ALPHABETA\x1a" (ASCII chop drops the trailing
#    Ctrl-Z of the '+' source) and the trailing Ctrl-Z is
#    added once at the end.
check_file 'CLPHA   TXT' '65 76 70 72 65 65 76 70 72 65 26' 11
check_file 'CETA    TXT' '66 69 84 65 65 76 70 72 65 26' 10
check_file 'CFIXED  TXT' '65 76 70 72 65 66 69 84 65 26 65 76 70 72 65 26' 16
# BETA.TXT was only read; its bytes are untouched.
check_file 'BETA    TXT' '66 69 84 65' 4

echo 'PASS: omitted destination (single self-refusal, '+' append), wildcard to fixed name (concatenated into one destination, one count), wildcard '+' list (one destination per first-source match with the '+' source appended), wildcard omitted self-refusals'
EOF
