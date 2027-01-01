#!/bin/bash
set -eu

source_dir=$(cd "$(dirname "$0")/.." && pwd)
root=$(cd "$source_dir/../../../.." && pwd)
cd "$source_dir"
for input in build/dos125.com build/boot.bin build/command/COMMAND.COM build/asm/ASM.COM build/trans/TRANS.COM; do
    [[ -f $input ]] || { echo "error: $input missing; run sh build.sh and build-work.sh first" >&2; exit 1; }
done
work=$(mktemp -d "$source_dir/build/scp-guest.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
: "${ANDLANG:=$root/andlang/target/debug/andlang}"
export ANDLANG
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR="$work/cache"

printf 'ORG 100H\r\nJP TARGET\r\nJPE TARGET\r\nTARGET: RET\r\n' >"$work/JP.ASM"
sed 's/$/\r/' >"$work/GUEST.Z80" <<'EOF'
 BIT 3,(HL)
 DJNZ LOOP
 SET 5,(HL)
 JP P,POS
 JP M,NEG
LOOP: NOP
POS: NOP
NEG: NOP
EOF
printf ' BOGUS A\r\n' >"$work/UNKNOWN.Z80"
printf 'BOGUS AX\r\n' >"$work/BAD.ASM"
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$work/scp.img" build/command/COMMAND.COM \
    build/asm/ASM.COM ASM build/trans/TRANS.COM TRANS \
    "$work/JP.ASM" JP "$work/GUEST.Z80" GUEST \
    "$work/UNKNOWN.Z80" UNKNOWN "$work/BAD.ASM" BAD
mkdir "$work/qemu"

docker run --rm -i --platform linux/amd64 \
    -v "$work/scp.img:/test/scp.img" -v "$work/qemu:/test/out" \
    -w /test/out qemutest:x86 bash -eu <<'EOF'
{
    snapshot() {
        echo "pmemsave 0xb8000 4000 poll-$1.bin"
        sleep .25
        od -An -v -tu1 "poll-$1.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >poll.txt
    }
    run_command() {
        expected=$1
        shift
        send_command "$@"
        for attempt in {1..60}; do
            snapshot "$attempt"
            if awk -v needle="$expected" 'BEGIN { needle=tolower(needle) } { line=tolower($0); if (index(line, needle)) seen=1; else if (seen && $0 == "A:") found=1 } END { exit !found }' poll.txt; then return 0; fi
            sleep .25
        done
        echo "timed out waiting for command to return: $expected" >&2
        exit 1
    }
    send_command() {
        for key in "$@"; do echo "sendkey $key"; sleep .08; done
        echo 'sendkey ret'
    }
    sleep 12
    echo 'sendkey ret'
    sleep 1
    echo 'sendkey ret'
    sleep 2
    run_command 'REN GUEST.COM GUEST.Z80' r e n spc g u e s t dot c o m spc g u e s t dot z 8 0
    run_command 'REN UNKNOWN.COM UNKNOWN.Z80' r e n spc u n k n o w n dot c o m spc u n k n o w n dot z 8 0
    run_command 'REN JP.COM JP.ASM' r e n spc j p dot c o m spc j p dot a s m
    run_command 'REN BAD.COM BAD.ASM' r e n spc b a d dot c o m spc b a d dot a s m
    run_command 'TRANS GUEST' t r a n s spc g u e s t
    run_command 'TRANS UNKNOWN' t r a n s spc u n k n o w n
    run_command 'ASM JP' a s m spc j p
    run_command 'TYPE JP.HEX' t y p e spc j p dot h e x
    echo 'pmemsave 0xb8000 4000 jphex.bin'
    run_command 'ASM BAD' a s m spc b a d
    echo 'pmemsave 0xb8000 4000 asmbad.bin'
    run_command 'TYPE GUEST.ASM' t y p e spc g u e s t dot a s m
    run_command 'TYPE UNKNOWN.ASM' t y p e spc u n k n o w n dot a s m
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/test/scp.img,if=floppy,format=raw -monitor stdio >monitor.log
for capture in screen jphex asmbad; do
    od -An -v -tu1 "$capture.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$capture.txt"
done
cat screen.txt
cat jphex.txt
cat asmbad.txt
# :05 address 0100, EB 02, 7A 00, C3, checksum D0.
grep -F ':05010000EB027A00C3D0' jphex.txt >/dev/null || { echo 'JP/JPE Intel HEX bytes differ' >&2; exit 1; }
grep -E 'TEST[[:space:]]+B,\[BX\],008H' screen.txt >/dev/null || { echo 'BIT did not translate to TEST B,[BX],008H' >&2; exit 1; }
grep -E 'DEC[[:space:]]+CH' screen.txt >/dev/null || { echo 'DJNZ did not translate to DEC CH' >&2; exit 1; }
grep -E 'JNZ[[:space:]]+LOOP' screen.txt >/dev/null || { echo 'DJNZ did not translate to JNZ LOOP' >&2; exit 1; }
grep -E 'OR[[:space:]]+B,\[BX\],020H' screen.txt >/dev/null || { echo 'SET did not translate to OR B,[BX],020H' >&2; exit 1; }
grep -E 'JNS[[:space:]]+POS' screen.txt >/dev/null || { echo 'JP P did not translate to JNS POS' >&2; exit 1; }
grep -E 'JS[[:space:]]+NEG' screen.txt >/dev/null || { echo 'JP M did not translate to JS NEG' >&2; exit 1; }
grep -F 'Opcode Error' screen.txt >/dev/null || { echo 'unknown TRANS opcode diagnostic missing' >&2; exit 1; }
grep -F 'Assembly errors' asmbad.txt >/dev/null || { echo 'ASM error diagnostic missing' >&2; exit 1; }
EOF

echo 'PASS: existing-built SCP JP/JPE and TRANS BIT/DJNZ/SET/JP P/M guest checks under QEMU'
