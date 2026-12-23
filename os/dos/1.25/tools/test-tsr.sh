#!/bin/bash
# INT 27h stay-resident test. Boots build/dos125.img with the TSR
# fixtures injected, then:
#
#   1. types TSR, which writes the magic 'TSRK' at PSP:200h, prints
#      'R' and stays resident through INT 27h (DX=0x210);
#   2. pmemsave after the prompt returns: the magic must be present;
#   3. types CHECK, a second program that prints 'C' and terminates;
#   4. pmemsave again: the magic must be at the SAME linear address,
#      intact, and the shell must be back at a fresh prompt.
#
# The address comparison is the proof: if the shell reused the
# resident block for CHECK, CHECK would overwrite PSP:200h and the
# magic would vanish or move. The final DIR proves the prompt loop
# still works after both launches.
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

mkdir -p build/tsr-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools/tests:/fixtures:ro" \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/tsr-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or memory dump from an earlier run stand in for
# this run's.
rm -f poll-*.bin tsr-after.bin check-after.bin screen.bin screen.txt monitor.log
bash /fixtures/inject-tsr.sh /disk.img tsr.img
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
    # No AUTOEXEC.BAT on the base image: DATINIT asks for DATE then TIME.
    echo 'sendkey ret'; sleep .2
    echo 'sendkey ret'; sleep .2
    # Launch TSR.COM: writes the resident magic, prints 'R', INT 27h.
    for key in t s r ret; do echo "sendkey $key"; sleep .2; done
    # Wait for the prompt to return, then dump conventional memory.
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 poll-tsr-$attempt.bin"
        sleep .3
        if [[ -s poll-tsr-$attempt.bin ]] && od -An -v -tu1 poll-tsr-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'RA>'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'TSR did not return to the prompt' >&2; exit 1; }
    echo 'pmemsave 0 655360 tsr-after.bin'
    # Launch CHECK.COM: must load above the resident block.
    for key in c h e c k ret; do echo "sendkey $key"; sleep .2; done
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 poll-check-$attempt.bin"
        sleep .3
        if [[ -s poll-check-$attempt.bin ]] && od -An -v -tu1 poll-check-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'CA>'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'CHECK did not return to the prompt' >&2; exit 1; }
    echo 'pmemsave 0 655360 check-after.bin'
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 45 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=tsr.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
awk '/^A>tsr$/ {tsr=1} tsr && /^RA>check$/ {check=1} check && /^CA>dir$/ {dir=1} END {exit !(tsr && check && dir)}' screen.txt || { echo 'TSR/CHECK/DIR echo sequence broken' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

# The resident magic: byte offset of 'TSRK' (54 53 52 4B) in each
# conventional-memory dump. The two addresses must be identical and
# the magic present in both.
find_magic() {
    od -An -v -tu1 "$1" | awk '
        { for (i = 1; i <= NF; i++) { buf = buf " " $i } }
        END {
            n = split(buf, a, " ")
            for (i = 1; i <= n - 3; i++) {
                if (a[i] == 84 && a[i+1] == 83 && a[i+2] == 82 && a[i+3] == 75) {
                    print i - 1
                    exit
                }
            }
        }'
}
addr_tsr=$(find_magic tsr-after.bin)
addr_check=$(find_magic check-after.bin)
[[ -n $addr_tsr ]] || { echo 'Resident magic TSRK not found after TSR' >&2; exit 1; }
[[ -n $addr_check ]] || { echo 'Resident magic TSRK not found after CHECK' >&2; exit 1; }
[[ $addr_tsr == "$addr_check" ]] || { echo "Resident magic moved: $addr_tsr -> $addr_check (CHECK overwrote the resident block)" >&2; exit 1; }
printf 'Resident magic TSRK at linear %s after TSR and after CHECK\n' "$addr_tsr"
echo 'PASS: INT 27h retained TSR.COM (magic TSRK intact at the same linear address); CHECK.COM ran above the resident block; prompt and DIR still work'
EOF
