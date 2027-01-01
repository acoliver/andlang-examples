#!/bin/bash
# Run the same session under COMMAND built from Microsoft's source and under
# the AndLang COMMAND, on the same kernel, and compare the screen after
# every step. Only the version banner, the seconds of the running clock and
# the minute stamped on the two files the session creates are masked.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
ref_source=${DOS125_SRC:-$root/msdos-ref/v1.25/source}
[[ $(git -C "$ref_source" rev-parse HEAD) == 2d04cacc5322951f187bb17e017c12920ac8ebe2 ]]
[[ $(shasum -a 256 "$ref_source/COMMAND.ASM" | awk '{print $1}') == 9f72c977dc3a3f8d34b0ea51d91617de72a3266a5cbe9661ba86c0fc68243617 ]]
[[ -n ${SKIP_BUILD:-} ]] || sh build.sh
bash tools/build-reference-command.sh
if [[ -z "${ANDLANG:-}" ]]; then
    ANDLANG=andlang
    [[ ! -x "$root/andlang/target/debug/andlang" ]] || ANDLANG=$root/andlang/target/debug/andlang
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$PWD/build/andlang-cache}
out=$PWD/build/command-screen-compare
rm -rf "$out"
mkdir -p "$out"
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/port.img" build/command/COMMAND.COM
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/reference.img" build/reference/COMMAND.COM

cp build/command/COMMAND.COM "$out/port.com"
cp build/reference/COMMAND.COM "$out/reference.com"

docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$out:/results" \
    -w /results qemutest:x86 bash -euo pipefail <<'EOF'
. /tools/tests/copy-lib.sh
export QEMU_EXTRA='-rtc base=2024-02-29T17:48:00'

# Wait until the screen has changed and then stayed the same.
settle() {
    local before=$1 previous='' same=0 i now
    for i in {1..150}; do
        sleep .25
        screen
        now=$(cat screen.txt)
        if [[ $now == "$previous" && $now != "$before" ]]; then
            same=$((same + 1))
            [[ $same -lt 5 ]] || return 0
        else
            same=0
        fi
        previous=$now
    done
    echo "screen did not settle" >&2
}
step_number=0
save() {
    step_number=$((step_number + 1))
    printf -v name '%s-%s-%02d.txt' "$tag" "$part" "$step_number"
    { echo "after: $1"
      sed -E 's/^(AndLang COMMAND|Command v\. 1\.17H?)$/<banner>/; s/[0-9]{2}\.[0-9]{2}$/SS.hh/
        s/^((A        TXT|T        BAT|BASE     TXT) .*:)[0-9]{2}([ap])/\1MM\3/' screen.txt; } >"$name"
}
line() {
    local before
    screen; before=$(cat screen.txt)
    type_keys "$1"; enter
    settle "$before"; save "$1"
}
key() {
    local before
    screen; before=$(cat screen.txt)
    type_keys "$1"
    settle "$before"; save "key $1"
}
skip_clock() {
    wait_text 'Enter new date:'; settle ''; save 'boot'
    line ''
    line ''
}
commands() {
    line 'dir hello.com'
    line 'dir nope'
    line 'dir hello.com /w'
    line ''
    line '   '
    line 'nosuch'
    line 'type nope'
    line 'type config.sys'
    line 'hello'
    line 'copy hello.com a.com'
    line 'copy hello.com hello.com'
    line 'copy nope x'
    line 'copy *.sys *.bak'
    line 'copy'
    line 'copy z:x y'
    line 'copy hello.com z:x'
    line 'copy hello.com z:'
    line 'copy hello.com+config.sys z:x'
    line 'copy hello.com+z:x y'
    line 'copy config.sys a.txt'
    line 'copy a.txt+'
    line 'dir a.txt'
    line 'rem z:x'
    line 'pause z:x'
    line 'dir /w z:'
    line 'dir z:'
    line 'type z:x'
    line 'del z:x'
    line 'z:x'
    line 'z:'
    line 'del'
    line 'del nope'
    line 'ren a.com'
    line 'ren a.com hello.com'
    line 'ren a.com b.com'
    line 'rem a remark'
    line 'pause'
    key x
    line 'del *.*'
    key q
    key n
    line 'date'
    line '13-1-2024'
    line '3-5-84'
    line 'date'
    line ''
    line 'date 13-1-84'
    line ''
    line 'time'
    line '25:00'
    line '9:05'
    line 'time'
    line ''
    line 'copy con bad.exe'
    line 'xx'
    key $'\x1a'
    line ''
    line 'bad'
    line 'copy con t.bat'
    line 'rem [%0][%1][%2]%%'
    line ''
    line 'dir %1'
    line 'pause'
    line 'hello'
    key $'\x1a'
    line ''
    line 't hello.com,two'
    key x
    line 'dir t.bat'
}
# A program destroys the transient part, and COMMAND must reload it from
# whatever disk is in the drive.
swap_disk() { echo "change floppy0 $1 raw"; sleep 1; }
reload() {
    line 'clobber'
    swap_disk blank.img; key x
    swap_disk blank.img; key y
    swap_disk short.img; key z
    swap_disk "$tag-other.img"; key x
    swap_disk "$tag-other.img"; key $'\x03'
    swap_disk blank.img; key y
    swap_disk "$tag-reload.img"; key z
    line 'dir hello.com'
}
# The image starts on the page after a two-paragraph header. The others are
# cut inside the header, cut before the last page, and larger than memory.
programs() {
    line 'test'
    line 'header'
    line 'cut'
    line 'huge'
    line 'stack'
    line 'dir *.exe'
}
# 115 files fill exactly five pages, and DIR /W /P fills one.
pages() {
    line 'dir p*.txt /p'
    for page in 1 2 3 4 5; do key x; done
    line 'dir /w /p'
    key x
    line 'dir p*.txt /p'
    key $'\x03'
}
# The source is larger than COPY's buffer, so the failed read follows a write.
append_abort() {
    line 'badread'
    line 'copy base.txt+big.bin /b'
    key a
    line 'dir base.txt'
}
append_ignore() {
    line 'badread'
    line 'copy base.txt+big.bin /b'
    key i
}
# The first bad write is silent without /V. Then Retry, Ignore and Abort.
verify_write() {
    line 'miswrite'
    line 'copy v.txt plain.txt'
    line 'copy v.txt retry.txt /v'
    key r
    line 'copy v.txt ignore.txt /v'
    key i
    line 'copy v.txt abort.txt /v'
    key a
    line 'type retry.txt'
}
nasm -f bin -o TEST.EXE /tools/tests/testexe.asm
head -c 20 TEST.EXE >HEADER.EXE
head -c 512 TEST.EXE >CUT.EXE
perl -0777 -pe 'substr($_, 4, 2) = pack "v", 0x500' TEST.EXE >HUGE.EXE
perl -0777 -pe 'substr($_, 14, 2) = pack "v", 0xA000' TEST.EXE >STACK.EXE
nasm -f bin -o CLOBBER.COM /tools/tests/clobber.asm
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=224 -DMEDIA=0xF0 \
    -o blank.img /tools/tests/blankfat.asm
cp blank.img short.img
head -c 200 /dev/zero >short.com
perl /tools/tests/fatdisk.pl add short.img COMMAND.COM short.com
for tag in reference port; do
    cp "$tag.img" "$tag-reload.img"
    perl /tools/tests/fatdisk.pl add "$tag-reload.img" CLOBBER.COM CLOBBER.COM
    cp "$tag.img" "$tag-programs.img"
    for file in TEST HEADER CUT HUGE STACK; do
        perl /tools/tests/fatdisk.pl add "$tag-programs.img" $file.EXE $file.EXE
    done
    # The same file with one byte of the transient part changed.
    perl -0777 -pe 'substr($_, length($_) - 256, 1) ^= "\x01"' "$tag.com" >other.com
    cp blank.img "$tag-other.img"
    perl /tools/tests/fatdisk.pl add "$tag-other.img" COMMAND.COM other.com
done
for tag in reference port; do
    # session runs its script in a subshell, so each part numbers from 1.
    part=commands; session "$tag.img" commands
    part=reload; session "$tag-reload.img" reload
    part=programs; session "$tag-programs.img" programs
done
printf p >page.txt
head -c 1000 /dev/zero | tr '\0' b >base.txt
# Every line differs, so bytes from another part of the file are noticed.
perl -e 'printf "%07d\n", $_ for 1 .. 12500' >big.bin
{ printf VERIFYME; head -c 292 /dev/zero | tr '\0' v; } >v.txt
head -c 100 v.txt >v-bad.txt
printf w >>v-bad.txt
tail -c +102 v.txt >>v-bad.txt
nasm -f bin -o miswrite.com /tools/tests/miswrite.asm
for tag in reference port; do
    cp "$tag.img" "$tag-pages.img"
    for ((n = 100; n < 215; n++)); do fat "$tag-pages.img" put "P$n.TXT" page.txt; done
    cp "$tag.img" "$tag-abort.img"
    fat "$tag-abort.img" put BASE.TXT base.txt
    fat "$tag-abort.img" put BIG.BIN big.bin
    # Fail 80 KiB into BIG.BIN, which is fragmented around COMMAND.COM.
    bad_sector=$(fat "$tag-abort.img" sector BIG.BIN 160)
    nasm -f bin -DBADSEC="$bad_sector" -o badread.com /tools/tests/badread.asm
    fat "$tag-abort.img" put BADREAD.COM badread.com
    cp "$tag-abort.img" "$tag-ignore.img"
    fat "$tag-abort.img" entry BASE.TXT >"$tag-base.entry"
    cp "$tag.img" "$tag-verify.img"
    fat "$tag-verify.img" put V.TXT v.txt
    fat "$tag-verify.img" put MISWRITE.COM miswrite.com
done
for tag in reference port; do
    part=pages; session "$tag-pages.img" pages
    part=abort; session "$tag-abort.img" append_abort
    part=ignore; session "$tag-ignore.img" append_ignore
    part=verify; session "$tag-verify.img" verify_write
done
for tag in reference port; do
    same_file "$tag-abort.img" BASE.TXT base.txt
    [[ $(fat "$tag-abort.img" entry BASE.TXT) == $(<"$tag-base.entry") ]] ||
        die "$tag: an aborted append changed the directory entry"
    fat "$tag-ignore.img" cat BASE.TXT >"$tag-appended.bin"
    [[ $(stat -c %s "$tag-appended.bin") -eq 101000 ]] || die "$tag: wrong size after an ignored read error"
    { cat base.txt; head -c 81920 big.bin; } >before-error.bin
    head -c 82920 "$tag-appended.bin" | cmp - before-error.bin
    same_file "$tag-verify.img" PLAIN.TXT v-bad.txt
    same_file "$tag-verify.img" RETRY.TXT v.txt
    same_file "$tag-verify.img" IGNORE.TXT v-bad.txt
done
# After the failed sector, both hold what the buffer had from the last read.
cmp reference-appended.bin port-appended.bin
bad=0
[[ $(ls reference-*.txt | wc -l) -eq $(ls port-*.txt | wc -l) ]] || die 'the sessions saved different numbers of screens'
for ref in reference-*.txt; do
    port=port-${ref#reference-}
    if ! diff -u "$ref" "$port" >"${ref%.txt}.diff"; then
        bad=$((bad + 1))
        [[ $bad -gt 12 ]] || { head -1 "$ref"; grep -E '^[-+]' "${ref%.txt}.diff" | head -24; }
    fi
done
[[ $bad -eq 0 ]] || die "$bad of $(ls reference-*.txt | wc -l) screens differ"
echo "PASS: $(ls reference-*.txt | wc -l) screens match COMMAND built from COMMAND.ASM"
EOF
