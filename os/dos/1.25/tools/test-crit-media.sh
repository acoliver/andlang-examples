#!/bin/bash
# QEMU test for live write-protected-media critical errors.
#
# Boots a disposable copy of build/dos125_qemu.img in QEMU with
# readonly=on, injects tools/tests/critmedia.asm, and drives the
# shell with sendkey. Unlike test-critical.sh, which synthesises
# INT 24h calls with synthetic AH/AL values, this fixture drives a
# real BIOS write that really fails: FCB create -> disk_write_lba ->
# disk_write (int 13h AH=03h) -> critical_error -> INT 24h. The fixture proves, in one run:
#   - the installed INT 24h handler is reached through the live
#     disk layer and sees AH=0x05 (directory write: region 2 << 1
#     | write) and AL=0 (drive 0) for a root directory sector;
#   - returning 1 twice then 0 lets the create finish, with three calls
#     and write-protect code 0 in DI;
#   - INT 26h fails with CF set and AX=0300h, without INT 24h;
#   - returning AL=2 (ABORT) on the next write takes
#     disk_write_lba's abort path and the program terminates, so
#     the shell re-prompts; the fixture never prints after the
#     second create.
# A '!' marker fails the test. The source image is opened
# read-only and the disposable copy is mounted readonly=on, so
# neither is modified.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125_qemu.img ]]; then
    echo 'error: build/dos125_qemu.img missing; run sh build.sh first' >&2
    exit 1
fi

source_md5_before=$(md5 -q build/dos125_qemu.img)

mkdir -p build/crit-media-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125_qemu.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/crit-media-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-critmedia.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img
critmedia_size=$(wc -c < /tmp/CRITMEDIA.COM | tr -d ' ')
rm -f poll-*.bin prompt-*.bin screen.bin screen.txt monitor.log

# Drive the shell: CRITMEDIA, then DIR to prove the shell regained
# control after the ABORT terminate.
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
    wait_screen ready '^A>$'
    for key in c r i t m e d i ret; do echo "sendkey $key"; sleep .3; done
    wait_screen failed '^RRI OK'
    wait_screen aborted '^RRI OKA>$'
    for key in d i r ret; do echo "sendkey $key"; sleep .3; done
    wait_screen listing '^CRITMEDI\.COM '
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,readonly=on -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -iqF 'A> CRITMEDI' screen.txt || { echo 'CRITMEDI did not run' >&2; exit 1; }
grep -q '^RRI OKA> dir$' screen.txt || { echo 'INT 24h live retry and ignore markers missing or out of order (expected "RRI OK" then a fresh prompt)' >&2; exit 1; }
grep -Fq '!' screen.txt && { echo 'CRITMEDI printed a fail marker' >&2; exit 1; }
grep -Fxq "CRITMEDI.COM $critmedia_size" screen.txt || { echo "DIR missing CRITMEDI.COM $critmedia_size" >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

echo "PASS: live write-protected write reached INT 24h with AH=0x05/AL=0; DI=0, two retries and an ignore finished the create, INT 26h returned AX=0300h, AL=2 (ABORT) terminated the program"
EOF

[[ $(md5 -q build/dos125_qemu.img) == "$source_md5_before" ]] || { echo 'error: build/dos125_qemu.img was modified' >&2; exit 1; }
echo 'PASS: production build/dos125_qemu.img left unchanged'
