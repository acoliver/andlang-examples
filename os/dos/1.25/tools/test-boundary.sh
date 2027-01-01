#!/bin/bash
# Durable QEMU regression for the DOS 1.25 FCB transfer boundaries
# (PARITY.md first kernel item). Runs AH=27h/28h boundary checks in a
# COM fixture against a disposable copy of build/dos125.img and asserts
# on the VGA text screen plus the persisted BND.DAT bytes.
#
# Builds a temporary copy of build/dos125.img, injects BNDRY.COM and
# pre-filled BND.DAT/BND2.DAT into the copy only, boots the copy,
# launches BNDRY, and asserts on the VGA text screen. Expectations
# follow MSDOS.ASM SETUP/PARTSEG as observed on the released
# source. The fixture must print 'KABCDEFGHIJKL MNOPQRSTUVWXYZ0123' and
# return to the prompt; 'X' marks a failed check. The test then
# reads BND.DAT from the disposable copy (see the end of this file).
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

mkdir -p build/boundary-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/boundary-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
bash /tools/tests/inject-boundary.sh /disk.img /tmp/test.img
cp /tmp/test.img ./test.img
rm -f poll-*.bin startup-*.bin done-*.bin listing-*.bin screen.bin screen.txt monitor.log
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

    for key in b n d r y ret; do echo "sendkey $key"; sleep .2; done
    # The fixture moves about 64 KiB each way on floppy, so wait for
    # the shell prompt that follows its marker line.
    for attempt in {1..150}; do
        echo "pmemsave 0xb8000 4000 done-$attempt.bin"
        sleep .3
        if [[ -s done-$attempt.bin ]] && od -An -v -tu1 "done-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q 'KABCD.*0123$'; then break; fi
    done
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    for attempt in {1..60}; do
        echo "pmemsave 0xb8000 4000 listing-$attempt.bin"
        sleep .3
        if [[ -s listing-$attempt.bin ]] && od -An -v -tu1 "listing-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | grep -Eq '^ +[0-9]+ File\(s\)'; then break; fi
    done
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 90 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fxq 'A:bndry' screen.txt || { echo 'BNDRY did not launch' >&2; exit 1; }
awk '/^[[:space:]]*KABCDEFGHIJKL MNOPQRSTUVWXYZ0123$/ {mark=1} mark && /^A:dir$/ {found=1} END {exit !found}' screen.txt || { echo 'BNDRY marker sequence wrong (expected KABCDEFGHIJKL MNOPQRSTUVWXYZ0123 then prompt)' >&2; exit 1; }
for banner in 'DOS 1.25 kernel (bare-metal)' 'AndLang COMMAND'; do
    found=0
    for capture in poll-*.bin; do
        [[ -s $capture ]] || continue
        if od -An -v -tu1 "$capture" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -Fq "$banner"; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { printf 'Missing startup banner: %s\n' "$banner" >&2; exit 1; }
done
grep -Fxq 'X' screen.txt && { echo 'BNDRY printed fail marker' >&2; exit 1; }
grep -Eq '^BND      DAT     5376([[:space:]]|$)' screen.txt || { echo 'BND.DAT size line missing (expected 5376 after beyond-EOF write)' >&2; exit 1; }

# The fixture's last step truncates BND.DAT to 2048 bytes and writes
# two records at RR=40, so the persisted file is 5376 bytes with a
# zero-filled 2048..5119 gap over clusters that held earlier data.
# Walk the chain in both FATs; allocation picks the free clusters.
read -r entry < <(od -An -tu2 -j$((19 * 512 + 192 + 26)) -N2 test.img)
[[ $entry == 85 ]] || { echo "BND.DAT first cluster is $entry, expected 85" >&2; exit 1; }
fat_value() {
    local cluster=$1 off word
    off=$((512 + cluster * 3 / 2))
    read -r word < <(od -An -tu2 -j"$off" -N2 test.img)
    echo $(( (word >> (4 * (cluster % 2))) & 4095 ))
}
cluster=$entry
: >bnd.dat
for step in 1 2 3 4 5 6; do
    [[ $cluster -ge 2 && $cluster -lt 0xFF8 ]] || { echo "BND.DAT chain ended before cluster $step" >&2; exit 1; }
    dd if=test.img bs=512 skip=$((33 + (cluster - 2) * 2)) count=2 status=none >>bnd.dat
    [[ $step != 2 || $cluster == 87 ]] || { echo "BND.DAT second cluster is $cluster, expected 87" >&2; exit 1; }
    cluster=$(fat_value "$cluster")
done
[[ $cluster -ge 0xFF8 ]] || { echo "BND.DAT chain continues past six clusters: $cluster" >&2; exit 1; }
cmp <(dd if=test.img bs=512 skip=1 count=9 status=none) <(dd if=test.img bs=512 skip=10 count=9 status=none) || { echo 'FAT copies differ' >&2; exit 1; }
# STORE allocates the gap without writing it, so the earlier data stays.
cmp <(tail -c +2049 bnd.dat | head -c 3072) <(head -c 3072 /dev/zero | tr '\0' O) || { echo 'Gap 2048..5119 was written' >&2; exit 1; }
cmp <(dd if=bnd.dat bs=128 skip=40 count=2 status=none) <(head -c 128 /dev/zero | tr '\0' I; head -c 128 /dev/zero | tr '\0' J) || { echo 'Records 40/41 are not I/J' >&2; exit 1; }
echo 'PASS: whole-record SETUP fit (status 2 at an exact segment end, NOROOM cursor reset, 511 records at offset zero), ordinary and extended FCBs, multi-piece records across EOF and cluster ends, zero-count WRTEOF, beyond-EOF gap write'
EOF
