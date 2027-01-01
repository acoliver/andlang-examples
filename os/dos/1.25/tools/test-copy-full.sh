#!/bin/bash
# COPY on a full disk and on creation errors. Run from os/dos/1.25
# after sh build.sh; an optional argument names the image to test.
#
# Three disposable images, each booted in QEMU and driven by keyboard:
#   space   two free clusters: every COPY that cannot fit reports
#           "Insufficient disk space" and leaves no destination (an
#           overwritten one is deleted, as in COMMAND.ASM); an
#           append keeps the original file and its directory entry.
#   none    no free cluster, including COPY CON.
#   create  full root and a hidden file: "File creation error". CREATE
#           checks only the hidden and system bits, so a read-only
#           file is overwritten.
# The images are then checked on the host (matching FATs, no lost or
# cross-linked clusters, exact bytes) and booted again from cold.
set -eu
cd "$(dirname "$0")/.."
image=${1:-build/dos125.img}
[[ -f $image ]] || { echo "error: $image missing; run sh build.sh first" >&2; exit 1; }
mkdir -p build/copy-full-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/$image:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-full-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
. /tools/tests/copy-lib.sh
rm -f ./*.img transcript.txt failures.txt feeder-failed

text() { awk -v n="$1" -v c="$2" 'BEGIN{while(length(s)<n)s=s c; printf "%s", substr(s,1,n)}'; }
{ text 999 b; printf '\032'; } >base.txt
text 4000 g >big.txt
text 2000 k >keep.txt
printf 'short' >bz.txt
printf 'old contents' >old.txt
: >zero.txt
{ cat big.txt big.txt; printf '\032'; } >ro-appended.txt

nospace='Insufficient disk space'
nocreate='File creation error'
none='        0 File(s) copied'

prepare() {
    cp /source.img "$1"
    fat "$1" put BASE.TXT base.txt
    fat "$1" put BIG.TXT big.txt
    fat "$1" put BZ.TXT bz.txt
    fat "$1" put KEEP.TXT keep.txt
    fat "$1" put OLD.TXT old.txt
    fat "$1" put ZERO.TXT zero.txt
}
prepare space.img
fat space.img fill 2
prepare none.img
fat none.img fill 0
prepare create.img
fat create.img put RO.TXT old.txt 21
fat create.img put HID.TXT old.txt 22
fat create.img fillroot
for name in BASE BIG KEEP; do
    for img in space none create; do fat "$img.img" entry $name.TXT >"$img-$name.entry"; done
done

space_cases() {
    run 'copy big.txt new1.txt' "$nospace" "$none"
    run 'copy big.txt /a new2.txt' "$nospace" "$none"
    run 'copy keep.txt+big.txt new3.txt' "$nospace" "$none"
    run 'copy base.txt+big.txt' "$nospace" "$none"
    run 'copy base.txt /b+big.txt /b' "$nospace" "$none"
    run 'copy base.txt+big.txt base.txt' "$nospace" "$none"
    run 'copy b*.txt all.txt' "$nospace" "$none"
    run 'copy big.txt old.txt' "$nospace" "$none"
    # BASE fits, BIG does not, and BZ must not be attempted afterwards.
    run 'copy b*.txt x*.txt' 'BASE     TXT' 'BIG      TXT' "$nospace" '        1 File(s) copied'
    run 'copy bz.txt after.txt' '        1 File(s) copied'
}
none_cases() {
    run 'copy big.txt new1.txt' "$nospace" "$none"
    # CLOSEFIL neither creates nor counts a copy with no data.
    run 'copy zero.txt empty.txt' "$none"
    # The old destination's cluster is reused, not lost.
    run 'copy bz.txt old.txt' '        1 File(s) copied'
    type_keys 'copy con new2.txt'; enter
    type_keys 'typed'; enter
    type_keys $'\x1a'; enter
    wait_prompt_after 'copy con new2.txt'
    expect_output 'copy con new2.txt' 'typed' '^Z' "$nospace" "$none"
    # KEEP has 48 free bytes in its last cluster; this line needs 64.
    local line
    line=$(text 62 w)
    type_keys 'copy keep.txt+con'; enter
    type_keys "$line"; enter
    type_keys $'\x1a'; enter
    wait_prompt_after 'copy keep.txt+con'
    expect_output 'copy keep.txt+con' "$line" '^Z' "$nospace" "$none"
}
create_cases() {
    run 'copy big.txt new1.txt' "$nocreate" "$none"
    run 'copy big.txt /a new2.txt' "$nocreate" "$none"
    run 'copy big.txt+keep.txt new3.txt' "$nocreate" "$none"
    run 'copy b*.txt all.txt' "$nocreate" "$none"
    run 'copy b*.txt x*.txt' 'BASE     TXT' "$nocreate" "$none"
    run 'copy big.txt ro.txt' '        1 File(s) copied'
    run 'copy ro.txt+big.txt' '        1 File(s) copied'
    run 'copy bz.txt hid.txt' "$nocreate" "$none"
    run 'copy bz.txt old.txt' '        1 File(s) copied'
}
session space.img space_cases
session none.img none_cases
session create.img create_cases

unchanged() {
    local img=$1 name=$2 file=$3
    same_file "$img.img" "$name.TXT" "$file"
    [[ $(fat "$img.img" entry "$name.TXT") == $(<"$img-$name.entry") ]] || die "$img: $name.TXT directory entry changed"
}
verify() {
    local img name
    for img in space none create; do
        fat "$img.img" check || die "$img.img is inconsistent"
        unchanged $img BASE base.txt
        unchanged $img BIG big.txt
        unchanged $img KEEP keep.txt
    done
    for name in NEW1 NEW2 NEW3 ALL OLD XIG XZ; do absent space.img "$name.TXT"; done
    same_file space.img XASE.TXT base.txt
    same_file space.img AFTER.TXT bz.txt
    # Two free plus the deleted OLD.TXT, less XASE and AFTER.
    [[ $(fat space.img free) -eq 1 ]] || die 'space: failed copies kept clusters'
    absent none.img NEW1.TXT
    absent none.img NEW2.TXT
    absent none.img EMPTY.TXT
    same_file none.img OLD.TXT bz.txt
    [[ $(fat none.img free) -eq 0 ]] || die 'none: free count changed'
    for name in NEW1 NEW2 NEW3 ALL XASE; do absent create.img "$name.TXT"; done
    same_file create.img RO.TXT ro-appended.txt
    same_file create.img HID.TXT old.txt
    same_file create.img OLD.TXT bz.txt
}
no_failures
verify

# Cold boot: the guest sees the same state the host checked.
space_reboot() {
    run 'dir new?.txt' 'File not found'
    run 'dir all.txt' 'File not found'
    run 'dir x?g.txt' 'File not found'
}
session space.img space_reboot
no_failures
verify
echo 'PASS: disk-full and create errors leave no partial output; appends keep the original'
EOF
