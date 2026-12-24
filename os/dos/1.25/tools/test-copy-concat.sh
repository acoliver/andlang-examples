#!/bin/bash
# Durable QEMU regression test for COPY concatenation and
# /A /B in the standalone AndLang COMMAND.COM. Run from
# os/dos/1.25.
#
# The test builds a temporary copy of build/dos125.img (the
# image built by build.sh with the standalone AndLang
# COMMAND.COM installed), injects the concatenation fixtures
# (tools/tests/inject-copy-concat.sh), boots the copy in QEMU
# with a writable drive, and drives the shell with sendkey.
# The original image is opened read-only and is never
# modified; the run writes only to the disposable copy.
# Re-running never sees a stale scrape: poll files and screen
# files are removed first.
#
# Fixtures and expectations:
#   ONE.TXT "ONE", TWO.TXT "TWO", THREE.TXT "THREE"
#   ZED.TXT "AB\x1aCD" (Ctrl-Z at byte 2)
#   PRE.TXT "P!", BIN.TXT "B\x1aXYZ", ZED2.TXT "Q\x1aRS"
#   EMPTY.TXT 0 bytes
#
#   1. COPY ONE.TXT+TWO.TXT+THREE.TXT CONCAT.TXT  -> 11 bytes
#      "ONETWOTHREE", ASCII mode (implied by '+') appends one
#      Ctrl-Z: size 12, bytes ONETWOTHREE\x1a, "1 File(s) copied" (one destination).
#      DIR CONCAT.TXT shows the size.
#   2. COPY BIN.TXT /B BINCOPY.TXT -> 5 bytes, Ctrl-Z kept
#      verbatim: "B\x1aXYZ", "1 File(s) copied".
#   3. COPY ZED2.TXT /A ZEDCOPY.TXT -> chopped at the Ctrl-Z:
#      size 2 "Q\x1a", "1 File(s) copied".
#   4. COPY ONE.TXT+ZED.TXT /B MIXED.TXT -> binary concat keeps
#      the Ctrl-Z: "ONEAB\x1aCD", size 8, "2 File(s) copied".
#   5. COPY PRE.TXT+ONE.TXT APPEND.TXT creates "P!ONE\\x1a";
#      COPY APPEND.TXT SNAP.TXT snapshots those 6 bytes.
#      COPY TWO.TXT+THREE.TXT APPEND.TXT replaces it with
#      "TWOTHREE\\x1a", size 9.
#   6. COPY EMPTY.TXT+ONE.TXT EMPTYOUT.TXT -> "ONE\\x1a", size 4.
#   7. COPY ZED.TXT /B ZED.TXT -> single self-copy refused; source unchanged.
#   8. COPY ONE.TXT /A SINGLE.TXT -> "ONE\\x1a", size 4.
#   9. COPY MISSING.TXT+ONE.TXT NOPE.TXT -> "File not found";
#      NOPE.TXT is not created.
#   10. COPY BIN.TXT /A /B OVERRIDE.TXT -> both /A and /B: SETASC
#       leaves ASCII unchanged (binary), size 5.
#   11. COPY BIN.TXT /B /A OVERRID2.TXT -> both /A and /B: SETASC
#       leaves ASCII unchanged (binary), size 5.
#   12. COPY ONE.TXT+TWO.TXT CONCAT.TXT replaces the first result;
#       COPY CONCAT.TXT CFIRST.TXT preserves the initial 12-byte result.
#   13. COPY ONE.TXT OSRC.TXT preserves the original source.
#   14. COPY ONE.TXT+ONE.TXT ONE.TXT is last because it mutates ONE.TXT.
#
# The final screen line is a fresh A> prompt; every destination is
# byte-compared on the disposable disk.
set -eu

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/copy-concat-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-concat-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or poll file from an earlier run stand in
# for this run's VGA memory.
rm -f poll-*.bin screen.bin screen.txt monitor.log test.img
# Build the temporary test image inside the container.
bash /tools/tests/inject-copy-concat.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

# With no AUTOEXEC.BAT, COMMAND runs DATINIT before the first
# prompt: it prints the banner, then asks for a date, then a
# time. The banner is visible while the date prompt is still
# waiting, so polling for the banner alone is not enough: answer
# each prompt with an empty line, then wait for the A> prompt
# before typing commands. The drive is writable (no snapshot=on)
# so the copies persist in test.img for the byte comparison
# below. QEMU key names: 'spc' for the space bar, 'dot' for '.',
# 'slash' for '/', 'shift-equal' for '+' (US layout puts '+'
# on shift-=). The first poll files can be stale because the
# monitor echoes commands before the file is written, so the
# poll loop also requires the file to be non-empty and to
# decode to the prompt. Each command is typed with a .1s pause
# per key and a 1s settle after the Enter: the timeout below
# allows for the command sequence and per-key pauses.
{
    wait_for_screen() {
        local text=$1 label=$2 attempt
        for attempt in {1..40}; do
            echo "pmemsave 0xb8000 4000 $label-$attempt.bin"
            sleep 1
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
    for key in c o p y spc o n e dot t x t shift-equal t w o dot t x t shift-equal t h r e e dot t x t spc c o n c a t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc c o n c a t dot t x t spc c f i r s t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in d i r spc c o n c a t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc b i n dot t x t spc slash b spc b i n c o p y dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc z e d 2 dot t x t spc slash a spc z e d c o p y dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc o n e dot t x t shift-equal z e d dot t x t spc slash b spc m i x e d dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc p r e dot t x t shift-equal o n e dot t x t spc a p p e n d dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc a p p e n d dot t x t spc s n a p dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc t w o dot t x t shift-equal t h r e e dot t x t spc a p p e n d dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc e m p t y dot t x t shift-equal o n e dot t x t spc e m p t y o u t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc z e d dot t x t spc slash b spc z e d dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc o n e dot t x t spc slash a spc s i n g l e dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc m i s s i n g dot t x t shift-equal o n e dot t x t spc n o p e dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc b i n dot t x t spc slash a spc slash b spc o v e r r i d e dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc b i n dot t x t spc slash b spc slash a spc o v e r r i d 2 dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc o n e dot t x t shift-equal t w o dot t x t spc c o n c a t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc o n e dot t x t spc o s r c dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc o n e dot t x t shift-equal o n e dot t x t spc o n e dot t x t ret; do echo "sendkey $key"; sleep .1; done
    # The self-append writes through the destination, so give the
    # shell a few seconds to finish before scraping; a short
    # pause left the echo half-typed in an earlier run.
    sleep 5
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

# The 25-row screen scrolls: the early prompts are gone by the
# end, so assertions rely on the byte comparisons below and on
# the messages that survive. The last commands' echoes and
# messages must be visible.
grep -q '^A>copy one.txt+one.txt one.txt$' screen.txt || { echo 'Final self-append COPY echo missing' >&2; exit 1; }
grep -q '^A>copy one.txt+two.txt concat.txt$' screen.txt || { echo 'Replacement COPY echo missing' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

# Byte-level comparison on the disposable disk. The root
# directory is sector 19; each entry's first cluster is at +26
# and its size at +28. The data sector for cluster c is
# 33 + (c-2)*2. Destinations were created by the guest, so
# locate them by name.
entry_off() {
    local name=$1
    local i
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
# Print the first n bytes of the file at directory entry $1.
file_bytes() {
    local entry=$1 n=$2
    local clus
    clus=$(cluster_of "$entry")
    if [[ $clus -eq 0 ]]; then
        dd if=test.img bs=1 skip=0 count="$n" status=none 2>/dev/null || true
        return
    fi
    dd if=test.img bs=1 skip=$(((33 + (clus - 2) * 2) * 512)) count="$n" status=none
}

check_file() {
    local name=$1 expect_hex=$2 expect_size=$3
    local entry
    entry=$(entry_off "$name") || exit 1
    local got_size
    got_size=$(size_of "$entry")
    if [[ $got_size -ne $expect_size ]]; then
        echo "$name: size $got_size, expected $expect_size" >&2
        exit 1
    fi
    local got
    got=$(file_bytes "$entry" "$expect_size" | od -An -v -tu1 | awk '{for (i=1; i<=NF; i++) {printf "%s%d", sep, $i; sep=" "}} END {print ""}')
    if [[ $got != "$expect_hex" ]]; then
        echo "$name: bytes [$got], expected [$expect_hex]" >&2
        exit 1
    fi
}

# 1. ASCII concatenation: 11 bytes of text plus one Ctrl-Z.
check_file 'CFIRST  TXT' '79 78 69 84 87 79 84 72 82 69 69 26' 12
# 2. /B keeps the Ctrl-Z verbatim.
check_file 'BINCOPY TXT' '66 26 88 89 90' 5
# 3. /A chops at the Ctrl-Z and appends one.
check_file 'ZEDCOPY TXT' '81 26' 2
# 4. Binary concatenation keeps the Ctrl-Z.
check_file 'MIXED   TXT' '79 78 69 65 66 26 67 68' 8
# 5. Snapshot the initial destination, then replace it in step 7.
check_file 'SNAP    TXT' '80 33 79 78 69 26' 6
# 7. Second concatenation overwrites the existing destination.
check_file 'APPEND  TXT' '84 87 79 84 72 82 69 69 26' 9
# 7. Zero-length first source contributes nothing.
check_file 'EMPTYOUTTXT' '79 78 69 26' 4
# 9. Single-source /A.
check_file 'SINGLE  TXT' '79 78 69 26' 4
# 10. /A then /B: both present, SETASC leaves ASCII unchanged (binary).
check_file 'OVERRIDETXT' '66 26 88 89 90' 5
# 11. /B then /A: both present, SETASC leaves ASCII unchanged (binary).
check_file 'OVERRID2TXT' '66 26 88 89 90' 5

# Single-source self-copy is refused without changing its source.
check_file 'OSRC    TXT' '79 78 69' 3
check_file 'ZED     TXT' '65 66 26 67 68' 5
check_file 'BIN     TXT' '66 26 88 89 90' 5

# 10. Missing source created nothing.
if entry_off 'NOPE    TXT' >/dev/null 2>&1; then
    echo 'NOPE.TXT was created from a missing source' >&2
    exit 1
fi

# 13. CONCAT.TXT was replaced by this later two-source copy.
check_file 'CONCAT  TXT' '79 78 69 84 87 79 26' 7

# 14. Keep self-append last: it modifies ONE.TXT.
# 14. Keep self-append last: it modifies ONE.TXT.
check_file 'ONE     TXT' '79 78 69 79 78 69 26' 7

echo 'PASS: COPY concatenation (/A and /B byte semantics, distinct destinations overwritten, source-equals-destination append, empty first source, switch precedence, missing source protection)'
EOF
