#!/bin/bash
# Focused QEMU regression test for TYPE's 64-byte FCB block reads.
# Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125.img (the image
# built by build.sh with the standalone AndLang COMMAND.COM
# installed), injects two test-only text fixtures
# (tools/tests/inject-type.sh), boots the copy in QEMU, drives the
# shell with sendkey, and asserts on the VGA text screen. The
# original image is opened read-only and is never modified; QEMU
# runs with snapshot=on on the copy as well. Re-running never sees
# a stale scrape: poll files and screen files are removed first.
#
# Fixtures:
#   LONG.TXT  151 bytes: 141 readable bytes (two full 64-byte DTA
#             blocks, then a 13-byte final short read), a Ctrl-Z
#             byte, and a 9-byte forbidden suffix. Only the first
#             141 bytes may print, in order, ending in
#             BLOCK-THREE-END. A reader that prints the whole
#             returned block without scanning for Ctrl-Z, or that
#             stops before processing a short read, fails.
#   SHORT.TXT 9 bytes: a single short read (actual 9, status 1).
#             All 9 bytes must print, then the prompt returns.
#
# Observable checks:
#   - TYPE LONG.TXT prints all eight readable lines in order and
#     never prints FORBIDDEN.
#   - TYPE SHORT.TXT prints SHORT-TXT and returns to the prompt.
#   - TYPE NOPE.TXT reports "File not found" and the shell
#     re-prompts.
#   - The final screen line is a fresh A> prompt.
set -eu

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/type-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/type-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or poll file from an earlier run stand in for
# this run's VGA memory.
rm -f poll-*.bin startup-*.bin screen.bin screen.txt monitor.log test.img
# Build the temporary test image inside the container.
bash /tools/tests/inject-type.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

# Wait for the standalone shell banner (the kernel auto-loads
# COMMAND.COM), then type the four commands. The screen holds 25
# rows: banner lines plus LONG.TXT's eight lines fit, and the
# earlier rows scroll away, so assertions check order, not that
# the kernel banner survives.
{
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 poll-$attempt.bin"
        sleep .3
        if [[ -s poll-$attempt.bin ]] && od -An -v -tu1 poll-$attempt.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | grep -q 'AndLang COMMAND'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'shell banner never appeared' >&2; exit 1; }
    # Startup DATE/TIME prompts: the banner prints before the
    # prompts, so polling for the banner alone races the input.
    # Answer each prompt with an empty line, then wait for the
    # first A> prompt before typing commands.
    answer_startup() {
        local phase=$1 prompt=$2 attempt
        for attempt in {1..30}; do
            echo "pmemsave 0xb8000 4000 startup-$phase-$attempt.bin"
            sleep .3
            if [[ -s startup-$phase-$attempt.bin ]] && od -An -v -tu1 "startup-$phase-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q "$prompt"; then
                echo 'sendkey ret'
                return 0
            fi
        done
        echo "startup prompt missing: $prompt" >&2
        exit 1
    }
    answer_startup date 'Enter new date:'
    answer_startup time 'Enter new time:'
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 startup-prompt-$attempt.bin"
        sleep .3
        if [[ -s startup-prompt-$attempt.bin ]] && od -An -v -tu1 "startup-prompt-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q '^A>$'; then break; fi
    done

    for key in t y p e spc l o n g dot t x t ret; do echo "sendkey $key"; sleep .3; done
    sleep 2
    for key in t y p e spc s h o r t dot t x t ret; do echo "sendkey $key"; sleep .3; done
    sleep 2
    for key in t y p e spc n o p e dot t x t ret; do echo "sendkey $key"; sleep .3; done
    sleep 2
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 45 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }

# LONG.TXT: all eight readable lines, in order. The Ctrl-Z stop
# means BLOCK-THREE-END is the last file byte printed; FORBIDDEN
# must not appear anywhere.
for line in 'BLOCK-ONE-BEGIN' 'BLOCK-ONE-CONTINUES' 'BLOCK-ONE-END' \
            'BLOCK-TWO-BEGIN' 'BLOCK-TWO-CONTINUES' 'BLOCK-THREE-BEGIN' \
            'PARTIAL-READ' 'BLOCK-THREE-END'; do
    [[ $(grep -c "^$line\$" screen.txt) -eq 1 ]] || { echo "Expected exactly one '$line' line" >&2; exit 1; }
done
if grep -q 'FORBIDDEN' screen.txt; then
    echo 'FORBIDDEN suffix printed past the Ctrl-Z' >&2
    exit 1
fi
awk '/^BLOCK-ONE-BEGIN$/ {a=NR} /^BLOCK-ONE-CONTINUES$/ {b=NR} /^BLOCK-ONE-END$/ {c=NR}
     /^BLOCK-TWO-BEGIN$/ {d=NR} /^BLOCK-TWO-CONTINUES$/ {e=NR} /^BLOCK-THREE-BEGIN$/ {f=NR}
     /^PARTIAL-READ$/ {g=NR} /^BLOCK-THREE-END$/ {h=NR}
     END {exit !(a && b > a && c > b && d > c && e > d && f > e && g > f && h > g)}' screen.txt \
    || { echo 'LONG.TXT lines out of order' >&2; exit 1; }

# SHORT.TXT: the 9-byte short read prints in full, exactly once.
# The file has no trailing CRLF, so the next prompt is glued to its
# last byte on the same row ('SHORT-TXTA>type nope.txt'); match the
# file text at the start of a row, not the whole row.
[[ $(grep -c '^SHORT-TXT' screen.txt) -eq 1 ]] || { echo 'SHORT-TXT line missing or repeated' >&2; exit 1; }

# Missing file: the NOTFND message prints, and the shell re-prompts.
[[ $(grep -c '^File not found$' screen.txt) -eq 1 ]] || { echo 'File not found missing or repeated' >&2; exit 1; }

# Prompt return: after the missing-file TYPE, the next command echo
# (TYPE NOPE.TXT) was typed at a fresh prompt, and the final line
# of the screen is the next A> prompt.
# The TYPE NOPE.TXT echo is glued to the end of the SHORT-TXT row
# (no trailing CRLF in SHORT.TXT), so match it mid-row; the other
# two echoes stand on their own rows.
grep -q 'A>type nope.txt$' screen.txt || { echo 'TYPE NOPE.TXT echo missing' >&2; exit 1; }
grep -q '^A>type long.txt$' screen.txt || { echo 'TYPE LONG.TXT echo missing' >&2; exit 1; }
grep -q '^A>type short.txt$' screen.txt || { echo 'TYPE SHORT.TXT echo missing' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

echo 'PASS: TYPE LONG.TXT printed all 141 readable bytes in 64-byte blocks and stopped at Ctrl-Z; SHORT.TXT short read printed; missing file reported and prompt returned'
EOF
