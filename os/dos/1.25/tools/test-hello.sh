#!/bin/bash
# Standalone COM launch test: HELLO.COM returns twice to the
# standalone COMMAND, then filtered DIR and TYPE.
#
# Boots build/dos125.img (built by build.sh with the standalone
# AndLang COMMAND.COM installed), waits for the shell banner,
# types HELLO twice, then DIR *.COM (filtered) and TYPE
# CONFIG.SYS. HELLO.COM (mkboot.and) prints '!' through INT 21h
# AH=02 and terminates with INT 20h; each launch must return to
# the prompt loop through the child's PSP[10..13] exit address
# (AH=26h NEWBASE snapshots the live vectors, AH=25h INT 22h
# handler installed at shell startup). The second HELLO proves
# the return is repeatable, not a one-off stack accident. The
# filtered DIR proves the shell still works after a child
# return; TYPE proves AH=27h block reads still work after it.
# The screen holds 25 rows: banner + two HELLO launches (one
# '!' row each, glued to the next prompt) + DIR *.COM (5 rows)
# + TYPE (5 rows) + final prompt, so nothing scrolls off.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

# Sizes for the DIR *.COM assertions (strip wc padding).
command_size=$(wc -c < build/command/COMMAND.COM | tr -d ' ')
. build/command/command.layout
kernel_size=$(wc -c < build/dos125.com | tr -d ' ')
config_size=$(printf 'DEVICE=\r\nSHELL=A:\\COMMAND.COM\r\nFILES=20\r\nBUFFERS=20\r\n' | wc -c | tr -d ' ')
startup_size=$(printf '%b' 'REM %0 %%\r\nHELLO\r\nDIR %1\r\nTYPE %2\r\n' | wc -c | tr -d ' ')

mkdir -p build/hello-test
docker run --rm -i --platform linux/amd64 \
    -e COMMAND_SIZE="$command_size" -e KERNEL_SIZE="$kernel_size" -e RES_SIZE="$RES_SIZE" \
    -e CONFIG_SIZE="$config_size" -e STARTUP_SIZE="$startup_size" \
    -v "$PWD/tools/tests:/fixtures:ro" \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/hello-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape from an earlier run stand in for this one.
TEST_ARGS=1 bash /fixtures/inject-loader.sh /disk.img args.img
rm -f frag.bin conventional.bin poll-*.bin startup.bin screen.bin screen.txt monitor.log
{
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 poll-$attempt.bin"
        sleep .3
        if [[ -s poll-$attempt.bin ]] && od -An -v -tu1 poll-$attempt.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | grep -q 'AndLang COMMAND'; then
            cp "poll-$attempt.bin" startup.bin
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'shell banner never appeared' >&2; exit 1; }
    # The base image has no AUTOEXEC.BAT, so startup follows COMMAND.ASM
    # DATINIT and waits for empty DATE and TIME entries first.
    echo 'sendkey ret'; sleep .2
    echo 'sendkey ret'; sleep .2
    for key in f r a g spc a dot t x t spc b dot s y s ret; do echo "sendkey $key"; sleep .2; done
    # Wait for FRAG's last cluster to execute before sampling child memory.
    found=0
    for attempt in {1..40}; do
        echo "pmemsave 0xb8000 4000 poll-frag-$attempt.bin"
        sleep .3
        if [[ -s poll-frag-$attempt.bin ]] && od -An -v -tu1 poll-frag-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -Eq 'LQ +A:'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'FRAG did not return' >&2; exit 1; }
    echo 'pmemsave 0 655360 frag.bin'
    for key in h e l l o ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in h e l l o ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in d i r spc shift-8 dot c o m ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    # TYPE reads the file over the child, so save memory first.
    echo "pmemsave 0 655360 conventional.bin"
    sleep .3
    for key in t y p e spc c o n f i g dot s y s ret; do echo "sendkey $key"; sleep .25; done
    found=0
    for attempt in {1..30}; do
        screen="poll-type-$attempt.bin"
        rm -f "$screen"
        echo "pmemsave 0xb8000 4000 $screen"
        sleep .3
        if [[ -s $screen ]] && od -An -v -tu1 "$screen" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -Eq 'BUFFERS=20 +A:'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'TYPE did not return' >&2; exit 1; }
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 45 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=args.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

# The commands scroll the banners away, so check them in the startup capture.
od -An -v -tu1 startup.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >startup.txt
grep -Fq 'DOS 1.25 kernel (bare-metal)' startup.txt || { echo 'Missing kernel banner' >&2; exit 1; }
[[ $(sed -n 2,3p startup.txt) == $'\nAndLang COMMAND' ]] || { echo 'Missing shell banner' >&2; exit 1; }

# COMMAND starts a new line before each prompt.
awk '/^A:frag a.txt b.sys$/ {args=1}
     /^LQ$/ && args {loaded=1}
     /^A:hello$/ && loaded {runs++}
     /^!$/ && runs {returns++}
     /^A:dir \*\.com$/ && runs == 2 && returns == 2 {returned=1}
     END {exit !returned}' screen.txt
# Compare the current IVT with the vectors in the last child PSP.
# The INT 22h vector (IVT offset 0x88) holds resume_shell in
# the shell's segment; the child PSP for the last launch sits
# directly above the resident part, RES_SIZE bytes from that
# shell segment (resident.asm).
read -r ip cs < <(od -An -tu2 -j136 -N4 conventional.bin)
(( cs > 0x1000 && ip >= 0x100 && ip < RES_SIZE ))
child=$(( cs * 16 + RES_SIZE ))
cmp -n 3071 /tmp/FRAG.COM frag.bin 0 "$((child + 256))"
cmp -n 12 frag.bin conventional.bin "$((child + 10))" 136
cmp -n 12 conventional.bin conventional.bin 136 "$((child + 10))"
printf "\xb4\x02\xb2\x21\xcd\x21\xcd\x20" | cmp -n 8 - conventional.bin 0 "$((child + 256))"
# Filtered DIR *.COM: four .COM files, in directory order.
[[ $(grep -Ec "^$(printf 'DOS125   COM%9d' "$KERNEL_SIZE")\$" screen.txt) -eq 1 ]] || { echo 'DOS125.COM line missing' >&2; exit 1; }
[[ $(grep -Ec "^$(printf 'COMMAND  COM%9d' "$COMMAND_SIZE")\$" screen.txt) -eq 1 ]] || { echo 'COMMAND.COM line missing' >&2; exit 1; }
[[ $(grep -c '^HELLO    COM        8$' screen.txt) -eq 1 ]] || { echo 'HELLO.COM line missing' >&2; exit 1; }
[[ $(grep -c '^        4 File(s)$' screen.txt) -eq 1 ]] || { echo 'Expected one 4 File(s) count' >&2; exit 1; }

# TYPE CONFIG.SYS prints the file's own lines, exactly once.
[[ $(grep -ci '^A:TYPE CONFIG\.SYS$' screen.txt) -eq 1 ]] || { echo 'TYPE CONFIG.SYS echo missing' >&2; exit 1; }
[[ $(grep -c '^DEVICE=$' screen.txt) -eq 1 ]] || { echo 'DEVICE= line missing' >&2; exit 1; }
[[ $(grep -c '^SHELL=A:\\COMMAND.COM$' screen.txt) -eq 1 ]] || { echo 'SHELL= line missing' >&2; exit 1; }
[[ $(grep -c '^FILES=20$' screen.txt) -eq 1 ]] || { echo 'FILES=20 line missing' >&2; exit 1; }
[[ $(grep -c '^BUFFERS=20$' screen.txt) -eq 1 ]] || { echo 'BUFFERS=20 line missing' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: fragmented FRAG.COM checked tail and both FCBs and exited via AH=00; HELLO.COM launched twice through AH=26h and returned to the standalone COMMAND each time; filtered DIR *.COM listed four files; TYPE CONFIG.SYS printed the file contents'
EOF
