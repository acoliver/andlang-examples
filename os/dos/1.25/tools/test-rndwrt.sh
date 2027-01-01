#!/bin/bash
# Durable QEMU regression for the DOS 1.25 random FCB services
# AH=21h (RNDRD), AH=22h (RNDWRT) and AH=28h (BLKWRT).
#
# Builds a temporary copy of build/dos125.img, injects RNDTEST.COM
# and a pre-filled RND.DAT into the copy only, boots the copy with
# snapshot=on, launches RNDTEST, and asserts on the VGA text screen.
# The fixture must print the marker sequence O W R B E D in order
# (open, random write, random read, block write, block read, invalid
# drive), then terminate back to the shell prompt. It also proves
# the block write advanced the FCB RR/NR cursor by the accepted
# record count and that an invalid drive byte (9) returns 0xFF
# without disturbing the file. After the run, the test reads RND.DAT
# from the disposable copy to prove the random write and the block
# write landed at the right byte offsets.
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

mkdir -p build/rndwrt-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/rndwrt-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
bash /tools/tests/inject-rndtest.sh /disk.img /tmp/test.img
cp /tmp/test.img ./test.img
rm -f poll-*.bin startup-*.bin screen.bin screen.txt monitor.log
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
    # first A: prompt before typing commands.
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
        if [[ -s startup-prompt-$attempt.bin ]] && od -An -v -tu1 "startup-prompt-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q '^A:$'; then break; fi
    done

    # A slow VM can still be echoing the command at a fixed deadline.
    wait_line() {
        local phase=$1 line=$2 attempt f
        for attempt in {1..40}; do
            f="poll-$phase-$attempt.bin"
            echo "pmemsave 0xb8000 4000 $f"
            sleep .3
            if [[ -s $f ]] && od -An -v -tu1 "$f" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -Fxq "$line"; then return; fi
        done
        echo "Missing $phase: $line" >&2
        echo quit
        exit 1
    }
    for key in r n d t e s t ret; do echo "sendkey $key"; sleep .35; done
    wait_line return 'OWRBED'
    for key in d i r ret; do echo "sendkey $key"; sleep .35; done
    wait_line listing '        7 File(s)'
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
grep -Fxq 'A:rndtest' screen.txt || { echo 'RNDTEST did not launch' >&2; exit 1; }
awk '/^OWRBED$/ {mark=1} mark && /^A:dir$/ {found=1} END {exit !found}' screen.txt || { echo 'RNDTEST marker sequence wrong (expected OWRBE then D, then prompt)' >&2; exit 1; }
grep -Fq 'X' screen.txt && { echo 'RNDTEST printed fail marker' >&2; exit 1; }
grep -Eq '^RND      DAT     1088  (1[0-2]| [1-9])-(3[01]|[12][0-9]|0[1-9])-[0-9][0-9]  (1[0-2]| [1-9]):[0-5][0-9][ap]$' screen.txt || { echo 'RND.DAT size+timestamp line missing (expected 1088 with nonzero date/time)' >&2; exit 1; }

# The random write at RR=32 with recsize 16 lands at byte offset 512;
# the block write of 4 records at RR=64 lands at offsets 1024..1087.
# Read RND.DAT from the disposable copy and verify the bytes.
read -r entry < <(od -An -tu2 -j$((19 * 512 + 192 + 26)) -N2 test.img)
read -r rnd_time < <(od -An -tu2 -j$((19 * 512 + 192 + 22)) -N2 test.img)
read -r rnd_date < <(od -An -tu2 -j$((19 * 512 + 192 + 24)) -N2 test.img)
read -r rnd_size < <(od -An -tu4 -j$((19 * 512 + 192 + 28)) -N4 test.img)
[[ $rnd_size -eq 1088 ]] || { echo "RND.DAT directory size is $rnd_size, expected 1088" >&2; exit 1; }
[[ $rnd_time -ne 0 && $rnd_date -ne 0 ]] || { echo "RND.DAT timestamp is zero (time=$rnd_time date=$rnd_date)" >&2; exit 1; }
(( (rnd_time >> 11) <= 23 && ((rnd_time >> 5) & 63) <= 59 && (rnd_time & 31) <= 29 ))
(( ((rnd_date >> 9) & 127) <= 119 && ((rnd_date >> 5) & 15) >= 1 && ((rnd_date >> 5) & 15) <= 12 && (rnd_date & 31) >= 1 && (rnd_date & 31) <= 31 ))
sector=$((33 + (entry - 2) * 2))
echo "RND.DAT first cluster sector: $sector"
read -r word < <(od -An -tu2 -j$((512+entry*3/2)) -N2 test.img)
next=$(( (word >> (4*(entry%2))) & 4095 ))
(( next >= 2 && next < 1425 && next != entry ))
cmp -n 4608 test.img test.img 512 5120
printf 'ABCDEFGHIJKLMNOP' | cmp -n 16 - test.img 0 "$((sector*512+512))"
for byte in {97..160}; do printf "\\$(printf '%03o' "$byte")"; done | cmp -n 64 - test.img 0 "$(((33+(next-2)*2)*512))"
echo 'PASS: random record read/write, block CX/RR/NR, invalid drive, mirrored FAT and all 80 persisted bytes'
EOF
