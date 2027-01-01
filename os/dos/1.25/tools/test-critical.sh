#!/bin/bash
# QEMU test for INT 24h critical-error dispatch.
#
# Boots a disposable copy of build/dos125.img (the standalone image
# with COMMAND.COM) in QEMU with snapshot=on and the source image
# opened read-only, injects tools/tests/crit24.asm, and drives the
# shell with sendkey. The fixture proves, in one run:
#   - the shell INT 24h handler returns AL=2 (ABORT) and
#     preserves AH (error class) and AL (drive) on entry;
#   - a handler installed through INT 21h AH=25h AL=24h receives
#     AH=0x02, AL=0 and its actual return (AL=1, RETRY) is honoured;
#   - the same handler returning AL=0 (IGNORE) then AL=2 (ABORT) is
#     honoured in order, proving the return value is not forced to
#     the default.
# The fixture prints "AFR" glued to the next prompt; DIR then lists
# CRIT24.COM, proving the shell regained control after the AH=00h
# terminate. A fail marker '!' fails the test.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi

source_md5_before=$(md5 -q build/dos125.img)

mkdir -p build/critical-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/critical-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-critical.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img
crit24_size=$(wc -c < /tmp/CRIT24.COM | tr -d ' ')
rm -f poll-*.bin prompt-*.bin screen.bin screen.txt monitor.log

# Drive the shell: CRIT24, then DIR to prove the shell regained
# control after the AH=00h terminate.
{
    wait_screen() {
        local phase=$1 pattern=$2 f
        for n in {1..60}; do
            f="poll-$phase-$n.bin"
            echo "pmemsave 0xb8000 4000 $f"
            echo 'pmemsave 0xb8000 2 flush.bin'
            sleep .3
            if [[ -s $f ]] && od -An -v -tu1 "$f" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -Eq "$pattern"; then return; fi
        done
        echo "Missing $phase: $pattern" >&2
        echo quit
        exit 1
    }
    wait_screen date 'Enter new date:'
    echo 'sendkey ret'
    wait_screen time 'Enter new time:'
    echo 'sendkey ret'
    wait_screen ready '^A:$'
    for key in c r i t 2 4 ret; do echo "sendkey $key"; sleep .3; done
    wait_screen prompt "Abort, Retry, Ignore"
    echo "sendkey a"
    wait_screen return '^AFR$'
    for key in d i r ret; do echo "sendkey $key"; sleep .3; done
    wait_screen listing '^        6 File\(s\)$'
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
grep -iqFx 'A:crit24' screen.txt || { echo 'CRIT24 did not run' >&2; exit 1; }
awk '/^AFR$/ {mark=1} mark && /^A:dir$/ {found=1} END {exit !found}' screen.txt || { echo 'INT 24h markers missing or out of order (expected AFR before the next prompt)' >&2; exit 1; }
grep -Fq '!' screen.txt && { echo 'CRIT24 printed a fail marker' >&2; exit 1; }
grep -Fxq "$(printf 'CRIT24   COM%9d' "$crit24_size")" screen.txt || { echo "DIR missing CRIT24.COM $crit24_size" >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }

echo "PASS: INT 24h shell handler returned AL=2 with AH preserved; custom handler via INT 21h AH=25h returned AL=1 (RETRY) and AL=0 (IGNORE) then AL=2 (ABORT), all honoured"
EOF

[[ $(md5 -q build/dos125.img) == "$source_md5_before" ]] || { echo 'error: build/dos125.img was modified' >&2; exit 1; }
echo 'PASS: production build/dos125.img left unchanged'
