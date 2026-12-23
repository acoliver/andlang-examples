#!/bin/bash
# Durable QEMU regression for the DOS 1.25 FCB transfer boundaries
# (PARITY.md first kernel item). Runs AH=27h/28h boundary checks in a
# COM fixture against a disposable copy of build/dos125.img and asserts
# on the VGA text screen plus the persisted BND.DAT bytes.
#
# Builds a temporary copy of build/dos125.img, injects BNDRY.COM and
# pre-filled BND.DAT/BND2.DAT into the copy only, boots the copy,
# launches BNDRY, and asserts on the VGA text screen. The fixture must
# print the marker sequence ABCDEFGHIJKL in order (601-byte write,
# 1024-byte read, zero-size WRTEOF default, DTA FF80h partial write,
# readback, FFE0h no-fit, FF80h trimmed read, beyond-EOF write,
# readback, gap zero-fill, 1024-byte write, extended-FCB block
# round-trip), then terminate back to the shell prompt. After the run,
# the test reads BND.DAT from the disposable copy to prove the
# beyond-EOF write landed at byte 5120 and the gap was zero-filled.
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
    # first A> prompt before typing commands.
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
        if [[ -s startup-prompt-$attempt.bin ]] && od -An -v -tu1 "startup-prompt-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q '^A>$'; then break; fi
    done

    for key in b n d r y ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
grep -Fxq 'A>bndry' screen.txt || { echo 'BNDRY did not launch' >&2; exit 1; }
grep -Fxq 'ABCDEFGHIJKL A>dir' screen.txt || grep -Fxq 'ABCDEFGHIJKL A>dir' screen.txt || { echo 'BNDRY marker sequence wrong (expected ABCDEFGHIJKL then prompt)' >&2; exit 1; }
grep -Fq 'X' screen.txt && { echo 'BNDRY printed fail marker' >&2; exit 1; }
grep -Eq '^BND\.DAT 5376([[:space:]]|$)' screen.txt || { echo 'BND.DAT size line missing (expected 5376 after beyond-EOF write)' >&2; exit 1; }

# The beyond-EOF write at RR=40 (byte 5120) must have extended the
# file to 5376 bytes and zero-filled the 2048..5120 gap. Read BND.DAT
# from the disposable copy: the first cluster is 82 (sector 193), the
# second is 86 (sector 201), and subsequent cluster numbers are followed
# from the FAT because the image's free-cluster layout can change. Record
# 40 must start with 'I', record 41 with 'J', and the first gap byte must
# be zero.
read -r entry < <(od -An -tu2 -j$((19 * 512 + 192 + 26)) -N2 test.img)
[[ $entry == 82 ]] || { echo "BND.DAT first cluster is $entry, expected 82" >&2; exit 1; }
# The third cluster begins at file offset 2048, the first byte of the gap.
read -r word < <(od -An -tu2 -j$((512 + 82 * 3 / 2)) -N2 test.img)
next=$(( (word >> (4 * (82 % 2))) & 4095 ))
[[ $next == 86 ]] || { echo "BND.DAT chain second cluster is $next, expected 86" >&2; exit 1; }
# Follow the file chain to its sixth cluster (file offset 5120). Check
# the zero-filled gap at the third cluster and both record heads at the
# sixth; the allocation scan can select different free cluster numbers.
fat_value() {
    local cluster=$1 off word
    off=$((512 + cluster * 3 / 2))
    read -r word < <(od -An -tu2 -j"$off" -N2 test.img)
    echo $(( (word >> (4 * (cluster % 2))) & 4095 ))
}
third=$(fat_value 86)
[[ $third -ge 2 && $third -lt 0xFF8 ]] || { echo "BND.DAT chain third cluster is invalid: $third" >&2; exit 1; }
sixth=$third
for step in 4 5 6; do
    sixth=$(fat_value "$sixth")
    [[ $sixth -ge 2 && $sixth -lt 0xFF8 ]] || { echo "BND.DAT chain ended before cluster $step" >&2; exit 1; }
done
third_sector=$((33 + (third - 2) * 2))
sixth_sector=$((33 + (sixth - 2) * 2))
dd if=test.img bs=1 skip=$((third_sector * 512)) count=1 status=none | od -An -tu1 | grep -q ' 0$' || { echo 'Gap byte at file offset 2048 is not zero' >&2; exit 1; }
dd if=test.img bs=1 skip=$((sixth_sector * 512)) count=1 status=none | od -An -tu1 | grep -q ' 73$' || { echo 'Record 40 first byte is not 0x49' >&2; exit 1; }
dd if=test.img bs=1 skip=$((sixth_sector * 512 + 128)) count=1 status=none | od -An -tu1 | grep -q ' 74$' || { echo 'Record 41 first byte is not 0x4A' >&2; exit 1; }
echo 'PASS: 601/1024 segment-fit records, zero-size WRTEOF default, DTA wrap partial counts, beyond-EOF gap zero-fill, extended-FCB block I/O'
EOF
