#!/bin/bash
# QEMU test for programs that need all the memory COMMAND can give them.
# The largest COM and the largest EXE must load intact, one byte or paragraph
# more must be refused, and COMMAND must reload its transient part after each
# program overwrites it, including when the DOS disk has been taken out. The
# batch file that runs them must continue throughout.
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
. build/command/command.layout
run=$(mktemp -d "$PWD/build/largest-program.XXXXXXXX")
trap 'rm -rf "$run"' EXIT
cp build/dos125.img "$run/probe.img"
cp build/dos125.img "$run/a.img"
docker run --rm -i --platform linux/amd64 -e TRANS_SIZE="$TRANS_SIZE" -e RES_SIZE="$RES_SIZE" \
    -v "$PWD/tools:/tools:ro" -v "$run:/results" -w /results qemutest:x86 bash -eu <<'GUEST'
set -o pipefail
t=/tools/tests
screen() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//;/^$/d'
}
# wait_for PATTERN TRIES: poll the screen every half second.
wait_for() {
    local n
    for ((n = 0; n < $2; n++)); do
        echo 'pmemsave 0xb8000 4000 poll.bin'
        echo 'pmemsave 0xb8000 2 flush.bin'
        sleep .5
        [[ -s poll.bin ]] || continue
        screen poll.bin >screen.txt
        if grep -Eq "$1" screen.txt; then return 0; fi
        if grep -q 'DAMAGED' screen.txt; then return 1; fi
    done
    return 1
}
boot() {
    qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
        -drive file="$1",if=floppy,index=0,format=raw -monitor stdio >monitor.log
}

nasm -f bin -DPROBE -o PROBE.COM $t/bigprog.asm
printf 'PROBE\r\n' >AUTOEXEC.BAT
perl $t/fatdisk.pl add probe.img PROBE.COM PROBE.COM
perl $t/fatdisk.pl add probe.img AUTOEXEC.BAT AUTOEXEC.BAT
{ wait_for '^[0-9A-F]{4} [0-9A-F]{4} ' 120 || true; echo quit; } | boot probe.img
line=$(grep -Eo '^[0-9A-F]{4} [0-9A-F]{4}' screen.txt) || { cat screen.txt; echo 'FAIL: no memory probe output' >&2; exit 1; }
program=$((16#${line% *}))
end=$((16#${line#* }))
transient=$((end - TRANS_SIZE / 16))
# EXELOAD counts whole 512-byte pages.
paras=$(((transient - program - 16) / 32 * 32))
com=$((65534 - 256 - 1))
echo "program segment $program, transient segment $transient, end $end; COM $com bytes, EXE $((paras * 16)) bytes"

# The COM's stack grows down over its last bytes, so stop checking below it.
nasm -f bin -DPARAS=$((0xFD0)) -o com.bin $t/bigprog.asm
nasm -f bin -DWAIT -DPARAS=$((0xFD0)) -o wait.bin $t/bigprog.asm
nasm -f bin -DEXE -DPARAS=$paras -o exe.bin $t/bigprog.asm
perl $t/bigprog.pl com com.bin $com BIGCOM.COM
perl $t/bigprog.pl com com.bin $((com + 1)) OVERCOM.COM
perl $t/bigprog.pl exe exe.bin $((paras * 16)) BIGEXE.EXE
perl $t/bigprog.pl exe exe.bin $((paras * 16 + 16)) OVEREXE.EXE
cp wait.bin SWAP.COM
perl $t/bigprog.pl com wait.bin $com SWAP.COM
printf 'ALL DONE\r\n' >DONE.TXT
printf 'BIGCOM\r\nOVERCOM\r\nBIGEXE\r\nOVEREXE\r\nSWAP\r\nTYPE DONE.TXT\r\n' >AUTOEXEC.BAT
for f in BIGCOM.COM OVERCOM.COM BIGEXE.EXE OVEREXE.EXE SWAP.COM DONE.TXT AUTOEXEC.BAT; do
    perl $t/fatdisk.pl add a.img $f $f
done
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=224 -DMEDIA=0xF0 \
    -o blank.img $t/blankfat.asm
{
    if wait_for '^SWAP DISK$' 1200; then
        echo 'change floppy0 blank.img raw'
        sleep 1
        echo 'sendkey ret'
        if wait_for '^and strike any key when ready$' 60; then
            echo 'change floppy0 a.img raw'
            sleep 1
            echo 'sendkey ret'
            wait_for '^ALL DONE$' 120 && sleep 1 && wait_for '^A:$' 20 || true
        fi
    fi
    echo quit
} | boot a.img
cat screen.txt
want() { [[ $(grep -Ec "$1" screen.txt) -eq $2 ]] || { echo "FAIL: expected $2 of: $1" >&2; exit 1; }; }
want '^COM FILLED$' 1
want '^EXE FILLED$' 1
want '^Program too big to fit in memory$' 2
want '^SWAP DISK$' 1
want '^Insert DOS disk in default drive$' 1
want '^ALL DONE$' 1
tail -1 screen.txt | grep -q '^A:$' || { echo 'FAIL: no final prompt' >&2; exit 1; }
GUEST
echo "PASS: largest COM and EXE ran above a $RES_SIZE byte resident COMMAND, larger ones were refused, and the transient part reloaded"
