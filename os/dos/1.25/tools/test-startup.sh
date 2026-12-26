#!/bin/bash
# Verify COMMAND startup without AUTOEXEC.BAT against COMMAND.ASM DATINIT.
# The shipped image has no AUTOEXEC.BAT, so first-entry startup must show
# DATE and TIME and then enter the command loop. The source image is read-only.
set -eu
cd "$(dirname "$0")/.."

[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
mkdir -p build/startup-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/tools/tests:/fixtures:ro" \
    -v "$PWD/build/startup-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
rm -f poll-*.bin time-*.bin shell-*.bin screen.bin screen.txt monitor.log
{
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 poll-$attempt.bin"
        sleep .3
        if [[ -s poll-$attempt.bin ]] && od -An -v -tu1 poll-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new date:'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'DATE startup prompt did not appear' >&2; exit 1; }
    echo 'sendkey ret'
    # TIME follows after DATE accepts the empty line.
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 time-$attempt.bin"
        sleep .3
        if [[ -s time-$attempt.bin ]] && od -An -v -tu1 time-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new time:'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'TIME startup prompt did not appear after DATE' >&2; exit 1; }
    echo 'sendkey ret'
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 shell-$attempt.bin"
        sleep .3
        if [[ -s shell-$attempt.bin ]] && od -An -v -tu1 shell-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'AndLang COMMAND'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'command prompt did not appear after DATE/TIME' >&2; exit 1; }
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -rtc base=2024-02-29T17:48:20,clock=vm \
    -drive file=/disk.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
while IFS= read -r expected; do
    [[ -z $expected ]] && continue
    grep -Fq "$expected" screen.txt || { echo "Missing startup output: $expected" >&2; exit 1; }
done < /fixtures/startup-no-autoexec.expected
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: no-AUTOEXEC startup runs DATE and TIME once, then reaches the prompt and executes DIR'
EOF
