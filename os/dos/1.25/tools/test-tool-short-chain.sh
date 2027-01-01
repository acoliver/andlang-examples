#!/bin/bash
# QEMU test for ASM, TRANS and HEX2BIN input whose cluster chain ends before
# the directory size. DOS returns status 1 for that read, the same as for end
# of file, so a tool that checks only the status accepts a truncated file.
# Each tool first converts an intact copy of the same file. The cut falls
# between two lines, so the part that remains is valid input.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/work.img ]] || { echo 'error: build/work.img missing; run sh build.sh first' >&2; exit 1; }
run=$(mktemp -d "$PWD/build/tool-short-chain.XXXXXXXX")
trap 'rm -rf "$run"' EXIT
cp build/work.img "$run/work.img"

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" -v "$run:/results" -w /results qemutest:x86 bash -eu <<'EOF'
disk=/tools/tests/fatdisk.pl
# Every line is 16 bytes, so 64 lines fill the first 1024-byte cluster.
{ printf 'ORG 100H      \r\n'; for i in {1..99}; do printf 'DB 1,2,3,4,5,6\r\n'; done; } >T.ASM
for i in {1..100}; do printf ' LD HL,(1234H)\r\n'; done >T.Z80
{ for i in {0..98}; do printf ':01%04X0041%02X \r\n' $((256 + i)) $(((0x100 - (0x43 + i)) & 255)); done; printf ':00000001FF\r\n'; } >T.HEX
printf 'TOOL-RETURNED\r\n' >DONE.TXT
failures=0
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }

# run_tool <case> <tool> <input> <clusters or ->
run_tool() {
    local img=$1.img n
    cp work.img "$img"
    printf '%s T\r\nTYPE DONE.TXT\r\n' "$2" >AUTOEXEC.BAT
    perl $disk del "$img" AUTOEXEC.BAT
    for n in "$3" DONE.TXT AUTOEXEC.BAT; do perl $disk add "$img" "$n" "$n"; done
    if [[ $4 != - ]]; then perl $disk cut "$img" "$3" "$4"; fi
    rm -f poll.bin flush.bin; : >screen.txt
    {
        for n in {1..120}; do
            echo 'pmemsave 0xb8000 4000 poll.bin'
            echo 'pmemsave 0xb8000 2 flush.bin'
            sleep .5
            [[ -s poll.bin ]] || continue
            od -An -v -tu1 poll.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//;/^$/d' >screen.txt
            if grep -q '^TOOL-RETURNED$' screen.txt; then break; fi
        done
        sleep 1
        echo quit
    } | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
        -drive file="$img",if=floppy,format=raw -monitor stdio >monitor.log || true
    echo "--- $1"; cat screen.txt
    grep -q '^TOOL-RETURNED$' screen.txt || fail "$1: no return to the batch file"
}
says() { grep -Fxq "$2" screen.txt || fail "$1: '$2' not printed"; }
silent() { if grep -Fq "$2" screen.txt; then fail "$1: printed '$2'"; fi; }
absent() { if perl $disk size "$1.img" "$2" >size.txt 2>/dev/null; then fail "$1: wrote $2, $(cat size.txt) bytes"; fi; }
present() { perl $disk size "$1.img" "$2" >size.txt 2>/dev/null || { fail "$1: $2 missing"; return 0; }; [[ $(cat size.txt) -gt 0 ]] || fail "$1: $2 is empty"; }

run_tool asm-intact ASM T.ASM -
silent asm-intact 'Source read error'; present asm-intact T.HEX
run_tool trans-intact TRANS T.Z80 -
says trans-intact 'Translation complete'; present trans-intact T.ASM
run_tool hex2bin-intact HEX2BIN T.HEX -
silent hex2bin-intact 'Error in HEX file'
present hex2bin-intact T.COM
[[ $(cat size.txt) == 99 ]] || fail "hex2bin-intact: T.COM is $(cat size.txt) bytes, not 99"

run_tool asm-short ASM T.ASM 1
says asm-short 'Source read error'; absent asm-short T.HEX
run_tool trans-short TRANS T.Z80 1
says trans-short 'File read error'; silent trans-short 'Translation complete'; absent trans-short T.ASM
# HEX2BIN.ASM reports status 1 as an error and still saves what it converted.
run_tool hex2bin-short HEX2BIN T.HEX 1
says hex2bin-short 'Error in HEX file--conversion aborted'

[[ $failures == 0 ]] || { echo "$failures checks failed"; exit 1; }
EOF
echo 'PASS: ASM, TRANS and HEX2BIN convert intact files and report a cluster chain that ends before the file size'
