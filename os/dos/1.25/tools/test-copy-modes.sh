#!/bin/bash
# Durable QEMU regression for COPY /A, /B and /V, Ctrl-Z handling,
# concatenation, source timestamps and binary byte preservation.
# Run from os/dos/1.25 after build.sh.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img || ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/dos125.img or build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/copy-modes-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-modes-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
rm -f poll-*.bin screen.bin screen.txt monitor.log test.img
bash /tools/tests/inject-copy-concat.sh /source.img /tmp/test.img
cp /tmp/test.img test.img

# Give BIN.TXT a known, valid DOS stamp so an exact binary copy
# must preserve both packed fields rather than merely set a stamp.
bin_entry=$((19 * 512 + 384))
printf '\x21\x4a\x65\x5a' | dd of=test.img bs=1 seek=$((bin_entry + 22)) conv=notrunc status=none

{
    wait_for_screen() {
        local text=$1 label=$2 attempt
        for attempt in {1..40}; do
            echo "pmemsave 0xb8000 4000 $label-$attempt.bin"
            sleep .3
            if [[ -s $label-$attempt.bin ]] && od -An -v -tu1 "$label-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q "$text"; then
                return 0
            fi
        done
        echo "$label prompt did not appear" >&2
        return 1
    }
    wait_for_screen 'Enter new date:' date
    echo 'sendkey ret'
    wait_for_screen 'Enter new time:' time
    echo 'sendkey ret'
    wait_for_screen 'AndLang COMMAND' shell
    sleep .5
    for key in c o p y spc b i n dot t x t spc slash b spc slash v spc b o u t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc z e d 2 dot t x t spc slash a spc z o u t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    for key in c o p y spc o n e dot t x t shift-equal t w o dot t x t shift-equal t h r e e dot t x t spc c a t dot t x t ret; do echo "sendkey $key"; sleep .1; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 90 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -q '^A>copy bin.txt /b /v bout.txt$' screen.txt || { echo 'COPY /B /V command echo missing' >&2; exit 1; }
grep -q '^A>copy zed2.txt /a zout.txt$' screen.txt || { echo 'COPY /A command echo missing' >&2; exit 1; }
grep -q '^A>copy one.txt+two.txt+three.txt cat.txt$' screen.txt || { echo 'concatenation command echo missing' >&2; exit 1; }
[[ $(grep -c '^1 File(s) copied$' screen.txt) -ge 2 ]] || { echo 'Expected successful single-file copies' >&2; exit 1; }
grep -q '^1 File(s) copied$' screen.txt || { echo 'Expected three-source concatenation to count one destination' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

entry_off() {
    local name=$1 i off
    for i in $(seq 0 223); do
        off=$((19 * 512 + i * 32))
        if [[ $(dd if=test.img bs=1 skip="$off" count=11 status=none) == "$name" ]]; then
            echo "$off"
            return 0
        fi
    done
    echo "missing directory entry: $name" >&2
    return 1
}
cluster_of() { od -An -tu2 -j$(( $1 + 26 )) -N2 test.img | tr -d ' '; }
size_of() { od -An -tu4 -j$(( $1 + 28 )) -N4 test.img | tr -d ' '; }
time_of() { od -An -tu2 -j$(( $1 + 22 )) -N2 test.img | tr -d ' '; }
date_of() { od -An -tu2 -j$(( $1 + 24 )) -N2 test.img | tr -d ' '; }
file_bytes() {
    local entry=$1 count=$2 cluster
    cluster=$(cluster_of "$entry")
    [[ $cluster -ne 0 ]] || { [[ $count -eq 0 ]] && return 0; echo 'nonempty file has no cluster' >&2; return 1; }
    dd if=test.img bs=1 skip=$(((33 + (cluster - 2) * 2) * 512)) count="$count" status=none
}
check_file() {
    local name=$1 expected=$2 count=$3 entry size actual
    entry=$(entry_off "$name")
    size=$(size_of "$entry")
    [[ $size -eq $count ]] || { echo "$name size $size, expected $count" >&2; exit 1; }
    actual=$(file_bytes "$entry" "$count" | od -An -v -tu1 | awk '{for(i=1;i<=NF;i++){printf "%s%d",sep,$i;sep=" "}} END{print ""}')
    [[ "$actual" == "$expected" ]] || { echo "$name bytes [$actual], expected [$expected]" >&2; exit 1; }
    echo "$entry"
}

# /B keeps the embedded Ctrl-Z and /V does not alter the copied bytes.
bin_src=$(entry_off 'BIN     TXT')
bin_dst=$(check_file 'BOUT    TXT' '66 26 88 89 90' 5)
[[ $(time_of "$bin_dst") -eq $(time_of "$bin_src") && $(date_of "$bin_dst") -eq $(date_of "$bin_src") ]] || { echo 'binary COPY did not preserve source timestamp' >&2; exit 1; }
[[ $(time_of "$bin_dst") -eq 18977 && $(date_of "$bin_dst") -eq 23141 ]] || { echo 'source timestamp fixture was not applied as expected' >&2; exit 1; }

# /A copies through the first Ctrl-Z, retaining it as the final byte.
ascii_dst=$(check_file 'ZOUT    TXT' '81 26' 2)
# '+' implies ASCII mode: concatenate all three inputs then add one Ctrl-Z.
concat_dst=$(check_file 'CAT     TXT' '79 78 69 84 87 79 84 72 82 69 69 26' 12)
check_timestamp() {
    local entry=$1 name=$2 packed_time packed_date
    packed_time=$(time_of "$entry")
    packed_date=$(date_of "$entry")
    (( packed_time != 0 && packed_date != 0 )) || { echo "$name timestamp is zero" >&2; exit 1; }
    (( (packed_time >> 11) <= 23 && ((packed_time >> 5) & 63) <= 59 && (packed_time & 31) <= 29 )) || { echo "$name time field is invalid" >&2; exit 1; }
    (( ((packed_date >> 9) & 127) <= 119 && ((packed_date >> 5) & 15) >= 1 && ((packed_date >> 5) & 15) <= 12 && (packed_date & 31) >= 1 && (packed_date & 31) <= 31 )) || { echo "$name date field is invalid" >&2; exit 1; }
}
check_timestamp "$ascii_dst" ZOUT.TXT
check_timestamp "$concat_dst" CAT.TXT

echo 'PASS: COPY /A truncation, /B and /V binary exactness, concatenation, generated ASCII timestamps and exact binary timestamp preservation'
EOF
chmod +x tools/test-copy-modes.sh