#!/bin/bash
# Production CALL 5 regression test for the DOS 1.25 kernel.
#
# Boots a disposable copy of the existing build/dos125.img,
# injects tools/tests/call5.asm into that copy, and runs CALL5
# followed by DIR. The production image is opened read-only and
# is never modified; QEMU runs with snapshot=on on the copy.
#
# The fixture reaches the production kernel through the PSP long
# call at PSP:0005 and prints one marker per sub-check, verifying
# SP across every CALL 5:
#   9  CL=09h routes to INT 21h AH=09h and prints 'C5-09$'
#      through DS:DX. A wrong AH, DS or DX prints something
#      else or nothing.
#   2  CL=24h (SETRNDREC) writes random record 263 into the
#      FCB at [33..35] and 0 at [36].
#   5  CL=25h returns AL=0 with the stack intact and no
#      side effect. CL=24h is the last dispatched function;
#      AH=FFh catches implementations that dispatch on AH
#      instead of CL or leave AL untouched.
# Any failure prints '!' and terminates. Success prints the
# sequence 'C5-0925' glued to the next prompt, and DIR then
# lists CALL5.COM, proving the shell regained control.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi

source_md5_before=$(md5 -q build/dos125.img)

mkdir -p build/call5-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/call5-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-call5.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img
    call5_size=$(wc -c < /tmp/CALL5.COM | tr -d ' ')
    rm -f poll-*.bin prompt-*.bin screen.bin screen.txt monitor.log

# Drive the shell: CALL5, then DIR to prove the shell regained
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
    for key in c a l l 5 ret; do echo "sendkey $key"; sleep .3; done
    wait_screen return '^C5-0925$'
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
grep -iqFx 'A:call5' screen.txt || { echo 'CALL5 did not run' >&2; exit 1; }
awk '/^C5-0925$/ {mark=1} mark && /^A:dir$/ {found=1} END {exit !found}' screen.txt || { echo 'CALL5 markers missing or out of order (expected C5-0925 before the next prompt)' >&2; exit 1; }
grep -Fq '!' screen.txt && { echo 'CALL5 printed a fail marker' >&2; exit 1; }
grep -Fxq "$(printf 'CALL5    COM%9d' "$call5_size")" screen.txt || { echo "DIR missing CALL5.COM $call5_size" >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }

echo "PASS: CALL 5 CL=09h printed C5-09, CL=24h SETRNDREC wrote RR 263, CL=25h rejected with AL=0, all with a balanced stack"
EOF

[[ $(md5 -q build/dos125.img) == "$source_md5_before" ]] || { echo 'error: build/dos125.img was modified' >&2; exit 1; }
echo 'PASS: production build/dos125.img left unchanged'
