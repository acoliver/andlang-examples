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
{
    sleep 8
    # The base image has no AUTOEXEC.BAT; accept startup DATE/TIME defaults.
    echo 'sendkey ret'; sleep .2
    echo 'sendkey ret'; sleep .2
    # Copy a known file from A: to a new file on B:.
    for key in c o p y spc a shift-semicolon c o n f i g dot s y s spc b shift-semicolon d r i v e b dot t x t ret; do
        echo "sendkey $key"
        sleep .12
    done
    sleep 2
    for key in b shift-semicolon ret; do echo "sendkey $key"; sleep .12; done
    sleep 1
    # An invalid drive (Z: is past the two floppies) must leave B: selected.
    for key in z shift-semicolon ret; do echo "sendkey $key"; sleep .12; done
    sleep 1
    # A valid drive beyond the equipment word (C: with two floppies) is
    # also invalid: AH=0Eh returns 0xFF and the prompt stays B>.
    for key in c shift-semicolon ret; do echo "sendkey $key"; sleep .12; done
    sleep 1
    # Read the copied file while B: is current, then switch back to A:.
    for key in t y p e spc d r i v e b dot t x t ret; do
        echo "sendkey $key"
        sleep .12
    done
    sleep 1
    for key in a shift-semicolon ret; do echo "sendkey $key"; sleep .12; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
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
