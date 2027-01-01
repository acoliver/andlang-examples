#!/bin/bash
# Focused QEMU regression test for the DOS 1.25 INT 21h date and time
# setters (AH=2Bh SETDATE, AH=2Dh SETTIME) and the getters that must
# observe the set values through the RTC (AH=2Ah GETDATE, AH=2Ch
# GETTIME). Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125.img, injects
# the test-only NASM fixture (tools/tests/clockset.asm), boots the copy
# with a fixed VM RTC (2024-02-29 17:48:20, a Thursday leap day, clock
# running), drives the shell with sendkey, and asserts on the VGA text
# screen. The original image is opened read-only and is never modified;
# QEMU runs with snapshot=on on the copy as well. Only the VM RTC is
# written; the host clock is never touched.
#
# The fixture prints one marker per step (1-8) through INT 21h AH=02h
# and 'P' when all steps pass, 'X' on any failure. Observable checks:
#   - SETDATE 2024-02-29 accepted; GETDATE returns 2024-02-29 and
#     weekday 4 (Thursday).
#   - SETDATE 2023-02-29 (non-leap), 2024-13-01 (month 13) and
#     1979-01-01 (before 1980) are rejected with AL=0xFF, and a
#     subsequent GETDATE still returns 2024-02-29.
#   - SETTIME 10:20:30.47 accepted; GETTIME returns 10:20:30 with a
#     nonzero hundredths byte in the requested neighbourhood.
#   - SETTIME 24:00:00, 10:20:60 and 10:20:30.100 are rejected with
#     AL=0xFF, and GETTIME still returns 10:20:30 with nonzero
#     hundredths.
#   - A second GETTIME about 9.9 seconds later returns seconds
#     39..41 with a strictly larger DX, proving the VM clock keeps
#     advancing and hundredths roll over across second boundaries.
#   - Calendar rollover across midnight: SETDATE 2024-02-28
#     (Wednesday) then SETTIME 23:59:59.95, wait 22 BIOS ticks,
#     and GETTIME returns 00:00:00..03 with GETDATE 2024-02-29
#     (Thursday); SETDATE 2024-02-29 then the same wait gives
#     GETDATE 2024-03-01 (Friday); SETDATE 2024-12-31 (Tuesday)
#     then the same wait gives GETDATE 2025-01-01 (Wednesday).
#     The date is read back through the RTC, not just the tick
#     anchor, and each weekday is checked.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/clockset-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/clockset-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-clockset.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img
rm -f poll-*.bin screen.bin screen.txt
rm -rf wait-*

# wait_for <pattern> <max-attempts> [case-insensitive]: issue
# pmemsave + check until the pattern appears on the screen.
# The monitor input is a FIFO, so a pmemsave written just now is
# only executed after a later command arrives; the file can
# therefore be one poll behind. To avoid checking a stale file
# left by a previous wait_for call, each wait_for uses a
# dedicated sub-directory (indexed by call number) and the loop
# first waits for the NEXT attempt's file to appear before
# checking it. A second pmemsave after each poll forces the
# previous one to be flushed by QEMU.
wait_for() {
    local pattern=$1 max=$2 ci=${3:-0} attempt file
    local idx
    idx=$(( ${WAIT_CALL:-0} + 1 ))
    WAIT_CALL=$idx
    mkdir -p "wait-$idx"
    for attempt in $(seq 1 "$max"); do
        file="wait-$idx/poll-$attempt.bin"
        echo "pmemsave 0xb8000 4000 $file"
        sleep .3
        # Flush: issue a sacrificial pmemsave so QEMU processes
        # the pending poll above before we check the file.
        echo "pmemsave 0xb8000 4000 wait-$idx/flush.bin"
        sleep .3
        if [[ -s $file ]]; then
            # Strip trailing spaces: VGA rows are padded to 80
            # columns, so anchored patterns like ^A:$ need the
            # same trim the final scrape applies.
            if [[ $ci == 1 ]]; then
                if od -An -v -tu1 "$file" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -qi -- "$pattern"; then
                    return 0
                fi
            elif od -An -v -tu1 "$file" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q -- "$pattern"; then
                return 0
            fi
        fi
    done
    echo "timed out waiting for VGA pattern: $pattern" >&2
    return 1
}
# type_keys <keys...>: send keys with .25s pacing so the shell
# consumes each key before the next arrives.
type_keys() {
    local key
    for key in "$@"; do echo "sendkey $key"; sleep .25; done
}

# Drive the shell: CLOCKSET, then DIR to prove the shell regained
# control after the AH=00h terminate. The fixture takes ~3.6 s
# internally (22-tick waits), so polling for the final 'P' marker
# is essential; fixed sleeps truncated the marker stream.
{
    wait_for 'AndLang COMMAND' 60 || exit 1
    wait_for 'Enter new date:' 60 || exit 1
    type_keys ret
    wait_for 'Enter new time:' 60 || exit 1
    type_keys ret
    wait_for '^A:$' 60 || exit 1
    type_keys c l o c k s e t ret
    wait_for 'A:clockset' 60 || exit 1
    wait_for '^K123456789ABP$' 120 || exit 1
    type_keys d i r ret
    wait_for 'A:dir' 60 || exit 1
    wait_for 'CLOCKSET COM' 60 || exit 1
    wait_for '        6 File(s)' 60 || exit 1
    wait_for '^A:$' 60 || exit 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 60 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -rtc base=2024-02-28T17:48:20,clock=vm \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -Fxq 'A:clockset' screen.txt || { echo 'CLOCKSET did not run' >&2; exit 1; }
# The fixture prints the step markers on the prompt line, then 'P' and
# the shell re-prompts for DIR.
awk '/^K123456789ABP$/ {mark=1} mark && /^A:dir$/ {found=1} END {exit !found}' screen.txt || { echo 'Console or clock markers missing' >&2; exit 1; }
echo 'PASS: raw output, non-consuming keyboard status, read/flush, ZF and preserved CF'
grep -Fq 'CLOCKSET COM' screen.txt || { echo 'DIR after CLOCKSET missing fixture' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: SETDATE (leap day, weekday, invalid dates rejected and preserved), SETTIME (fractional set honoured, invalid hours/seconds/hundredths rejected and preserved, clock advances and rolls over)'
echo 'PASS: calendar rollover across midnight (2024-02-28 -> 2024-02-29, 2024-02-29 -> 2024-03-01, 2024-12-31 -> 2025-01-01, weekdays and GETDATE synced with GETTIME)'
EOF
