#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
mkdir -p build/drive-test
cp build/dos125.img build/drive-test/a.img
cp build/dos125.img build/drive-test/b.img
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/drive-test:/disks" -w /results qemutest:x86 bash -eu <<'EOF'
# Two BIOS floppy units are required: INT 11h must report both, and
# INT 13h requests for unit 1 must reach the second image.
screen() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//'
}
wait_for() {
    local pattern=$1
    for attempt in {1..180}; do
        echo 'pmemsave 0xb8000 4000 poll.bin'
        sleep .25
        if [[ -s poll.bin ]]; then
            screen poll.bin >screen.txt
            grep -Eq "$pattern" screen.txt && return 0
        fi
    done
    echo "Timed out waiting for VGA pattern: $pattern" >&2
    screen poll.bin >&2 || true
    echo quit
    return 1
}
send_keys() {
    for key in "$@"; do echo "sendkey $key"; sleep .12; done
}
{
    # Accept the startup date and time defaults only when each prompt is visible.
    wait_for 'Enter new date' || exit 1
    echo 'sendkey ret'
    wait_for 'Enter new time' || exit 1
    echo 'sendkey ret'
    wait_for '^A>$' || exit 1

    # Copy a known file from A: to a new file on B:.
    send_keys c o p y spc a shift-semicolon c o n f i g dot s y s spc b shift-semicolon d r i v e b dot t x t ret
    wait_for '1 File' || exit 1
    wait_for '^A>$' || exit 1

    send_keys b shift-semicolon ret
    wait_for '^B>$' || exit 1
    # An invalid drive (Z: is past the two floppies) must leave B: selected.
    send_keys z shift-semicolon ret
    wait_for 'Invalid drive specification' || exit 1
    wait_for '^B>$' || exit 1
    # C: is past the two-floppy equipment word and must also leave B: selected.
    send_keys c shift-semicolon ret
    wait_for 'Invalid drive specification' || exit 1
    wait_for '^B>$' || exit 1

    # Read the copied file while B: is current, then switch back to A:.
    send_keys t y p e spc d r i v e b dot t x t ret
    wait_for 'DEVICE=' || exit 1
    wait_for '^B>$' || exit 1
    send_keys a shift-semicolon ret
    wait_for '^A>$' || exit 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disks/a.img,if=floppy,index=0,format=raw \
    -drive file=/disks/b.img,if=floppy,index=1,format=raw \
    -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
grep -q '^1 File(s) copied$' screen.txt || { echo 'COPY to B: did not complete' >&2; exit 1; }
grep -q '^Invalid drive specification$' screen.txt || { echo 'Invalid drive was not rejected' >&2; exit 1; }
# Both Z: and C: (past NUMDRV=2) must be rejected, and the prompt must
# still show B> for the type that follows.
count=$(grep -c '^Invalid drive specification$' screen.txt || true)
[ "$count" -ge 2 ] || { echo "Expected at least two invalid-drive rejections, got $count" >&2; exit 1; }
grep -qi '^B>type driveb.txt$' screen.txt || { echo 'Invalid drive changed the current drive from B:' >&2; exit 1; }
grep -q '^DEVICE=$' screen.txt || { echo 'Copied file was not readable from B:' >&2; exit 1; }
grep -q '^A>$' screen.txt || { echo 'Could not switch back to A:' >&2; exit 1; }
grep -aFq 'DRIVEB  TXT' /disks/b.img || { echo 'Copied file is absent from the B: image directory' >&2; exit 1; }
echo 'PASS: QEMU dual-floppy A:/B: selection, invalid-selection preservation, and COPY to B:'
EOF
