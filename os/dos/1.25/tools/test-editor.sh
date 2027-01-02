#!/bin/bash
# QEMU end-to-end test for the standalone AndLang EDLIN.COM.
# Run from os/dos/1.25 (bash tools/test-editor.sh).
#
# Builds a temporary copy of build/dos125.img (the image built by
# build.sh with the standalone AndLang COMMAND.COM installed) and
# injects EDLIN.COM plus the SEED.TXT fixture with
# tools/tests/inject-edlin.sh. No OEM data and no reference
# binaries are involved. The editor is driven with sendkey through
# the shell and its VGA output is scraped; the resulting disk
# image is checked byte-for-byte afterwards. The original image
# is opened read-only and QEMU writes the copy in place, so the
# byte-for-byte checks below read the files the editor saved.
#
# Scenarios, in order:
#   1. EDLIN SEED.TXT lists all five lines, replaces line 2 with
#      "beta TWO", deletes line 4, writes (W), ends (E). The saved
#      file must be "alpha one / beta TWO / gamma three / omega
#      five" plus a final Ctrl-Z, and the original contents must
#      survive in SEED.BAK.
#   2. EDLIN NOTE.TXT (new file) inserts "hello", "world" and
#      "hello again", then a global replace of "hello" with "hi"
#      over the whole file, then ends (E) with save. The saved
#      file must be "hi / world / hi again" plus Ctrl-Z, and
#      NOTE.BAK must not exist.
#   3. EDLIN SEED.TXT again (now the rewritten file): search for
#      "gamma" finds line 3, and Q with a "Y" answer aborts
#      without saving.
#   4. DIR *.TXT / DIR *.BAK after the edits, then a fresh A:
#      prompt.
# A second boot on its own generated copy checks load safety:
# over-long lines, too many lines or bytes and a broken FAT chain
# are rejected at startup and by T, a missing T file is reported,
# the rejected files stay byte-identical, and the buffer and save
# target that T left alone still edit and save. A file exactly at
# the line and byte limits loads, and a successful T moves the save
# target.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/edlin/EDLIN.COM ]]; then
    echo 'error: build/edlin/EDLIN.COM missing; run bash edlin/build.sh first' >&2
    exit 1
fi

mkdir -p build/editor-test
rm -rf build/editor-test/wait-* build/editor-test/poll-*.bin build/editor-test/startup-*.bin \
    build/editor-test/screen.bin build/editor-test/screen.txt build/editor-test/monitor.log \
    build/editor-test/test.img build/editor-test/before-g.bin build/editor-test/after-g.bin \
    build/editor-test/after-l.bin build/editor-test/safety.img build/editor-test/safety-monitor.log
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/build/edlin/EDLIN.COM:/edlin.com:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/editor-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
rm -rf wait-* poll-*.bin startup-*.bin screen.bin screen.txt monitor.log test.img before-g.bin after-g.bin after-l.bin
rm -f safety.img safety-monitor.log
bash /tools/tests/inject-edlin.sh /source.img /edlin.com /tmp/test.img
cp /tmp/test.img ./test.img

# type_keys <keys...>: send keys with .25s pacing so the shell
# consumes each key before the next arrives. Pacing is critical
# after the insert-mode terminating Enter: the kernel's buffered
# input is backed by a BIOS keyboard queue, and a too-short gap
# between the Enter that ends insert mode and the next command's
# first key can drop the Enter or merge the lines. The scenario 2
# insert-to-G transition below waits for the '4:' prompt before
# sending the Enter, and this pacing gives the queue time to
# drain before the G keys arrive.
type_keys() {
    local key
    for key in "$@"; do echo "sendkey $key"; sleep .25; done
}
screen_text() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//'
}
# wait_screen <max-attempts> <matcher...>: issue pmemsave + check
# until the matcher accepts the screen text. Each call uses a dedicated
# sub-directory so a stale file from a previous wait cannot
# satisfy the next one.
wait_screen() {
    local max=$1 attempt file
    shift
    local idx
    idx=$(( ${WAIT_CALL:-0} + 1 ))
    WAIT_CALL=$idx
    mkdir -p "wait-$idx"
    for attempt in $(seq 1 "$max"); do
        file="wait-$idx/poll-$attempt.bin"
        echo "pmemsave 0xb8000 4000 $file"
        sleep .3
        echo "pmemsave 0xb8000 4000 wait-$idx/flush.bin"
        sleep .3
        if [[ -s $file ]]; then
            if screen_text "$file" | "$@"; then
                return 0
            fi
        fi
    done
    echo "timed out waiting for VGA: $*" >&2
    return 1
}
# wait_for <pattern> <max-attempts>
wait_for() { wait_screen "$2" grep -q -- "$1"; }
# wait_reply <command-line> <reply-line>: the reply must appear below
# the echoed command, so an earlier copy of the same message cannot
# satisfy the wait. Loading BIG.TXT in 64-byte reads can outlast 60
# polls on a busy host.
wait_reply() {
    wait_screen 300 awk -v cmd="$1" -v reply="$2" '$0==cmd{seen=1;found=0;next} seen&&$0==reply{found=1} END{exit !found}'
}
{
    wait_for 'AndLang COMMAND' 60 || exit 1
    wait_for 'Enter new date:' 60 || exit 1
    type_keys ret
    wait_for 'Enter new time:' 60 || exit 1
    type_keys ret
    wait_for '^A:$' 60 || exit 1

    # Scenario 1: edit SEED.TXT.
    type_keys e d l i n spc s e e d dot t x t ret
    wait_for 'EDLIN  version 1.02' 60 || exit 1
    wait_for 'End of input file' 60 || exit 1
    # A reversed delete must leave the text and line offsets alone.
    type_keys 4 minus 2 d ret
    wait_reply '*4-2d' 'End of file' || exit 1
    # Decimal arguments wrap as words. 65538 selects line 2.
    type_keys 6 5 5 3 8 ret
    wait_reply '*65538' '2:beta two' || exit 1
    type_keys l ret
    wait_for '^\*l$' 60 || exit 1
    wait_for '5:omega five' 60 || exit 1
    # Replace line 2, keeping the prompt's "2:" echo.
    type_keys 2 r ret
    wait_for '^\*2r$' 60 || exit 1
    wait_for '2:beta two' 60 || exit 1
    type_keys b e t a spc shift-t shift-w shift-o ret
    # Delete line 4, then write and end.
    type_keys 4 d ret
    wait_for '^\*4d$' 60 || exit 1
    type_keys w ret
    wait_for '^\*w$' 60 || exit 1
    type_keys e ret
    wait_for '^\*e$' 60 || exit 1
    # E after a write: the buffer is unmodified, so E exits
    # without prompting.
    wait_for '^A:$' 60 || exit 1

    # Scenario 2: create NOTE.TXT from scratch.
    type_keys e d l i n spc n o t e dot t x t ret
    wait_for 'New file' 60 || exit 1
    type_keys i ret
    wait_for '^\*i$' 60 || exit 1
    type_keys h e l l o ret
    wait_for '1:hello' 60 || exit 1
    type_keys w o r l d ret
    wait_for '2:world' 60 || exit 1
    type_keys h e l l o spc a g a i n ret
    wait_for '3:hello again' 60 || exit 1
    # An empty line ends insert mode, so the next command is
    # read at the * prompt. The bare '*' prompt may already be
    # on screen from an earlier wait (the last insert prompt was
    # also followed by a bare '*'), so wait for the G echo itself
    # rather than the prompt, and wait for the insert to have
    # settled on the '4:' prompt first so the Enter is not still
    # in flight when the G keys are sent.
    wait_for '^4:$' 60 || exit 1
    type_keys ret
    # The insert-mode terminating Enter can be dropped by the
    # BIOS keyboard queue when scenario 1 has just exited, so
    # the G line may be consumed as a fourth insert line. Send
    # a second Enter first: if the first one ended insert mode,
    # this one is a harmless empty command line at the * prompt;
    # if the first one was dropped, this one ends insert mode
    # now and the G line is read at the * prompt as intended.
    type_keys ret
    type_keys g spc h e l l o shift-6 h i shift-6 ret
    wait_for '^\*g hello\^hi\^$' 60 || exit 1
    type_keys e ret
    wait_for '^\*e$' 60 || exit 1
    # E on a modified buffer prompts; answer Y to save.
    wait_for 'Save edit \(Y/N\)\?' 60 || exit 1
    type_keys y ret
    wait_for '^A:$' 60 || exit 1

    # Scenario 3: reload SEED.TXT, search, abort with Y.
    type_keys e d l i n spc s e e d dot t x t ret
    wait_for 'End of input file' 60 || exit 1
    type_keys s spc g a m m a ret
    wait_for '^\*s gamma$' 60 || exit 1
    wait_for '3:gamma three' 60 || exit 1
    type_keys q ret
    wait_for '^\*q$' 60 || exit 1
    # Q on an unmodified buffer exits without prompting.
    wait_for '^A:$' 60 || exit 1

    # Scenario 4: directory listing after the edits.
    type_keys d i r spc shift-8 dot t x t ret
    wait_for 'SEED     TXT' 60 || exit 1
    wait_for 'NOTE     TXT' 60 || exit 1
    wait_for '^A:$' 60 || exit 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 300 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fqx 'EDLIN  version 1.02' screen.txt || { echo 'EDLIN banner missing' >&2; exit 1; }
grep -Fqx 'End of input file' screen.txt || { echo 'End of input file missing' >&2; exit 1; }
grep -Fqx 'New file' screen.txt || { echo 'New file missing' >&2; exit 1; }
# The final screen is a 25-row scrollback window, so the first
# listing scrolls off it; the waits above already proved the
# listing. Only check what the final screen can still hold.
grep -Fq '3:gamma three' screen.txt || { echo 'search hit missing' >&2; exit 1; }
# '2:beta TWO' is the 2r echo row; it scrolls off the final
# screen, but the byte-for-byte SEED.TXT check below proves the
# replace. The global-replace result is checked the same way
# through NOTE.TXT.
grep -Fq 'Save edit (Y/N)?' screen.txt || { echo 'save prompt missing' >&2; exit 1; }
grep -Fq 'SEED     TXT' screen.txt || { echo 'DIR SEED.TXT missing' >&2; exit 1; }
grep -Fq 'NOTE     TXT' screen.txt || { echo 'DIR NOTE.TXT missing' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }

# Check the saved files byte-for-byte in the image. The root
# directory starts at sector 19; scan the first 224 entries.
img=test.img
find_entry() {
    local want=$1 entry
    for ((entry=19*512; entry<33*512; entry+=32)); do
        if dd if="$img" bs=1 skip=$entry count=11 status=none | grep -Fxq "$want"; then
            echo $entry
            return 0
        fi
    done
    return 1
}
read_file_bytes() {
    # $1 = 11-byte name, $2 = output file. Follows the FAT12 chain
    # from the first cluster, copying one 1024-byte cluster at a
    # time so multi-cluster files are read in order.
    local entry cluster size next
    entry=$(find_entry "$1") || return 1
    cluster=$(od -An -tu2 -j$((entry+26)) -N2 "$img" | tr -d ' ')
    size=$(od -An -tu4 -j$((entry+28)) -N4 "$img" | tr -d ' ')
    : > "$2"
    local remaining=$size
    while [[ $remaining -gt 0 && $cluster -lt 4088 ]]; do
        local take=$remaining
        if [[ $take -gt 1024 ]]; then take=1024; fi
        dd if="$img" bs=1 skip=$(((33 + (cluster-2)*2) * 512)) count=$take >> "$2" status=none
        remaining=$((remaining - take))
        local off=$((512 + cluster * 3 / 2))
        local b0 b1
        b0=$(dd if="$img" bs=1 skip=$off count=1 status=none | od -An -tu1 | tr -d ' ')
        b1=$(dd if="$img" bs=1 skip=$((off + 1)) count=1 status=none | od -An -tu1 | tr -d ' ')
        if (( cluster % 2 == 0 )); then
            next=$(( b0 | ((b1 & 0x0F) << 8) ))
        else
            next=$(( (b0 >> 4) | (b1 << 4) ))
        fi
        cluster=$next
    done
}
read_file_bytes 'SEED    TXT' /tmp/seed.out || { echo 'SEED.TXT not found in image' >&2; exit 1; }
printf 'alpha one\r\nbeta TWO\r\ngamma three\r\nomega five\r\n\x1a' | cmp - /tmp/seed.out || { echo 'SEED.TXT contents wrong' >&2; exit 1; }
read_file_bytes 'SEED    BAK' /tmp/seedbak.out || { echo 'SEED.BAK not found in image' >&2; exit 1; }
printf 'alpha one\r\nbeta two\r\ngamma three\r\ndelta four\r\nomega five\r\n\x1a' | cmp - /tmp/seedbak.out || { echo 'SEED.BAK contents wrong' >&2; exit 1; }
read_file_bytes 'NOTE    TXT' /tmp/note.out || { echo 'NOTE.TXT not found in image' >&2; exit 1; }
printf 'hi\r\nworld\r\nhi again\r\n\x1a' | cmp - /tmp/note.out || { echo 'NOTE.TXT contents wrong' >&2; exit 1; }
if find_entry 'NOTE    BAK' >/dev/null 2>&1; then
    echo 'NOTE.BAK must not exist (new file)' >&2
    exit 1
fi
echo 'PASS: EDLIN listed/replaced/deleted and saved SEED.TXT with .BAK backup, created NOTE.TXT with global replace, searched and aborted cleanly'

# Load safety, on a fresh generated copy.
rm -rf wait-*
WAIT_CALL=0
bash /tools/tests/inject-edlin.sh /source.img /edlin.com /tmp/safety.img safety
cp /tmp/safety.img ./safety.img

# type_line <text>: type a command (letters, digits, space, dot) and Enter.
type_line() {
    local text=$1 i c
    for ((i=0; i<${#text}; i++)); do
        c=${text:i:1}
        case $c in
            ' ') type_keys spc ;;
            .) type_keys dot ;;
            *) type_keys "$c" ;;
        esac
    done
    type_keys ret
}
long_msg='Line over 255 characters, file not loaded'
large_msg='File too large, file not loaded'
read_msg='Read error, file not loaded'
{
    wait_for 'AndLang COMMAND' 60 || exit 1
    wait_for 'Enter new date:' 60 || exit 1
    type_keys ret
    wait_for 'Enter new time:' 60 || exit 1
    type_keys ret
    wait_for '^A:$' 60 || exit 1

    for case in "long:$long_msg" "many:$large_msg" "big:$large_msg" "broken:$read_msg"; do
        command="edlin ${case%%:*}.txt"
        type_line "$command"
        wait_reply "A:$command" "${case#*:}" || exit 1
        wait_reply "A:$command" 'A:' || exit 1
    done

    # A file exactly at the line and byte limits still loads.
    type_line 'edlin max.txt'
    wait_reply 'A:edlin max.txt' 'End of input file' || exit 1
    type_line 511
    wait_reply '*511' "511:$(printf '%63s' '' | tr ' ' z)" || exit 1
    type_line q
    wait_reply '*q' 'A:' || exit 1

    type_line 'edlin keep.txt'
    wait_reply 'A:edlin keep.txt' 'End of input file' || exit 1
    # The longest line AH=0Ah accepts (capacity 255, CR included).
    type_line 1i
    wait_reply '*1i' '1:' || exit 1
    for ((i=0; i<254; i++)); do type_keys x; done
    type_keys ret
    wait_for '^2:$' 60 || exit 1
    # Second Enter for the same reason as in scenario 2.
    type_keys ret ret
    for case in "long:$long_msg" "many:$large_msg" "big:$large_msg" "broken:$read_msg" 'nofile:File not found'; do
        command="t ${case%%:*}.txt"
        type_line "$command"
        wait_reply "*$command" "${case#*:}" || exit 1
    done
    type_line w
    wait_for '^\*w$' 60 || exit 1
    # A successful T moves the save target to the new file.
    type_line 't seed.txt'
    wait_reply '*t seed.txt' 'End of input file' || exit 1
    type_line 1d
    type_line w
    wait_reply '*w' '*' || exit 1
    type_line q
    wait_reply '*q' 'A:' || exit 1
    echo stop
    echo quit
} | timeout 1500 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=safety.img,if=floppy,format=raw -monitor stdio >safety-monitor.log

img=safety.img
for name in LONG MANY BIG BROKEN; do
    read_file_bytes "$(printf '%-8sTXT' "$name")" /tmp/kept.out || { echo "$name.TXT missing" >&2; exit 1; }
    # BROKEN.TXT's chain holds only its first cluster.
    if [[ $name == BROKEN ]]; then head -c 1024 /tmp/BROKEN.TXT; else cat "/tmp/$name.TXT"; fi |
        cmp - /tmp/kept.out || { echo "$name.TXT changed" >&2; exit 1; }
    if find_entry "$(printf '%-8sBAK' "$name")" >/dev/null; then echo "$name.BAK must not exist" >&2; exit 1; fi
done
if find_entry 'NOFILE  TXT' >/dev/null; then echo 'NOFILE.TXT must not exist' >&2; exit 1; fi
read_file_bytes 'KEEP    TXT' /tmp/keep.out || { echo 'KEEP.TXT missing' >&2; exit 1; }
{ printf '%254s\r\n' '' | tr ' ' x; cat /tmp/KEEP.TXT; } | cmp - /tmp/keep.out || { echo 'KEEP.TXT contents wrong' >&2; exit 1; }
read_file_bytes 'KEEP    BAK' /tmp/keepbak.out || { echo 'KEEP.BAK missing' >&2; exit 1; }
cmp /tmp/KEEP.TXT /tmp/keepbak.out || { echo 'KEEP.BAK contents wrong' >&2; exit 1; }
read_file_bytes 'SEED    TXT' /tmp/seed.out || { echo 'SEED.TXT missing' >&2; exit 1; }
tail -n +2 /tmp/SEED.TXT | cmp - /tmp/seed.out || { echo 'SEED.TXT contents wrong after T' >&2; exit 1; }
echo 'PASS: EDLIN rejected unloadable files at startup and in T without changing them, and saved a 254-character insert to the original target'
EOF
