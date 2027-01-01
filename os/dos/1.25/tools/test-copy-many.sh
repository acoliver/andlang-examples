#!/bin/bash
# COPY joins with more than 16 inputs. Run from os/dos/1.25 after
# sh build.sh; an optional argument names the image to test.
#
#   some  20 wildcard matches (one spanning clusters), 20 '+' names,
#         a 20-file append, and 20 destinations plus a shared '+' file.
#   full  every free root slot but one holds a source, so the join
#         fills the last slot; a further new name is refused, and the same
#         sources listed twice then replace the result.
# The joined bytes are compared on the host after QEMU has exited.
set -eu
cd "$(dirname "$0")/.."
image=${1:-build/dos125.img}
[[ -f $image ]] || { echo "error: $image missing; run sh build.sh first" >&2; exit 1; }
mkdir -p build/copy-many-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/$image:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-many-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
. /tools/tests/copy-lib.sh
rm -f ./*.img ./*.exp transcript.txt failures.txt feeder-failed

letters=abcdefghijklmnopqrstuvwxyz

cp /source.img some.img
: >seq.exp
for i in {0..19}; do
    c=${letters:i:1}
    if (( i == 10 )); then
        awk 'BEGIN{for(i=0;i<1500;i++)printf "%c", 65+i%23}' >part
    else
        printf '<%s>' "$c" >part
    fi
    cat part >>seq.exp
    fat some.img put "$(printf 'S%02d.SEQ' $i)" part
    fat some.img put "${c^^}" part
done
cp seq.exp plus.exp
printf '\032' >>seq.exp
printf '\032' >>plus.exp
printf '=' >tail
fat some.img put T.END tail

# S00 names itself first, so the other 19 are appended to it.
cp seq.exp append.exp

cp /source.img full.img
count=$(( $(fat full.img slots) - 1 ))
: >all.exp
for ((i = 0; i < count; i++)); do
    printf '%s%s' "${letters:i/26:1}" "${letters:i%26:1}" >part
    cat part >>all.exp
    fat full.img put "$(printf 'F%03d.SRC' $i)" part
done
printf '\032' >>all.exp
(( count > 200 )) || die "only $count root slots for the full-root case"

some_cases() {
    run 'copy *.seq all.txt' '        1 File(s) copied'
    run 'copy a+b+c+d+e+f+g+h+i+j+k+l+m+n+o+p+q+r+s+t plus.txt' '        1 File(s) copied'
    run 'copy s00.seq+*.seq' '        1 File(s) copied'
    local names=() i
    for i in {0..19}; do names+=("$(printf 'S%02d      SEQ' "$i")"); done
    run 'copy *.seq+t.end *.two' "${names[@]}" '       20 File(s) copied'
}
full_cases() {
    run 'copy /b *.src /b all.txt' '        1 File(s) copied'
    run 'copy *.src+*.src twice.txt' 'File creation error' '        0 File(s) copied'
    run 'copy /b *.src+*.src /b all.txt' '        1 File(s) copied'
}
session some.img some_cases
session full.img full_cases
no_failures

fat some.img check || die 'some.img is inconsistent'
same_file some.img ALL.TXT seq.exp
same_file some.img PLUS.TXT plus.exp
same_file some.img S00.SEQ append.exp
for i in {0..19}; do
    case $i in
        0) head -c -1 append.exp >part ;;
        10) awk 'BEGIN{for(i=0;i<1500;i++)printf "%c", 65+i%23}' >part ;;
        *) printf '<%s>' "${letters:i:1}" >part ;;
    esac
    printf '=\032' >>part
    same_file some.img "$(printf 'S%02d.TWO' $i)" part
done
fat full.img check || die 'full.img is inconsistent'
absent full.img TWICE.TXT
head -c $((2 * count)) all.exp >raw.exp
cat raw.exp raw.exp >double.exp
same_file full.img ALL.TXT double.exp
[[ $(fat full.img slots) -eq 0 ]] || die 'full root not filled'
echo "PASS: joins of 20 and $count inputs persisted byte-exact"
EOF
