#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
image=${DOS_IMAGE:-build/dos125.img}
[[ -f $image ]] || { echo "error: $image missing; run sh build.sh first" >&2; exit 1; }
mkdir -p build/drive-test
rm -f build/drive-test/{poll,screen}.bin
for disk in a b swap-a one two; do cp "$image" "build/drive-test/$disk.img"; done
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/$image:/source.img:ro" -v "$PWD/build/drive-test:/disks" -v "$PWD/tools:/tools:ro" -w /disks qemutest:x86 bash -eu <<'EOF'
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
    wait_for '^A:$' || exit 1

    # Copy a known file from A: to a new file on B:.
    send_keys c o p y spc a shift-semicolon c o n f i g dot s y s spc b shift-semicolon d r i v e b dot t x t ret
    wait_for '1 File' || exit 1
    wait_for '^A:$' || exit 1

    send_keys b shift-semicolon ret
    wait_for '^B:$' || exit 1
    # An invalid drive (Z: is past the two floppies) must leave B: selected.
    send_keys z shift-semicolon ret
    wait_for 'Invalid drive specification' || exit 1
    wait_for '^B:$' || exit 1
    # C: is past the two-floppy equipment word and must also leave B: selected.
    send_keys c shift-semicolon ret
    wait_for 'Invalid drive specification' || exit 1
    wait_for '^B:$' || exit 1

    # Read the copied file while B: is current, then switch back to A:.
    send_keys t y p e spc d r i v e b dot t x t ret
    wait_for 'DEVICE=' || exit 1
    wait_for '^B:$' || exit 1
    send_keys a shift-semicolon ret
    wait_for '^A:$' || exit 1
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
grep -q '^        1 File(s) copied$' screen.txt || { echo 'COPY to B: did not complete' >&2; exit 1; }
grep -q '^Invalid drive specification$' screen.txt || { echo 'Invalid drive was not rejected' >&2; exit 1; }
# Both Z: and C: (past NUMDRV=2) must be rejected, and the prompt must
# still show B: for the type that follows.
count=$(grep -c '^Invalid drive specification$' screen.txt || true)
[ "$count" -ge 2 ] || { echo "Expected at least two invalid-drive rejections, got $count" >&2; exit 1; }
grep -qi '^B:type driveb.txt$' screen.txt || { echo 'Invalid drive changed the current drive from B:' >&2; exit 1; }
grep -q '^DEVICE=$' screen.txt || { echo 'Copied file was not readable from B:' >&2; exit 1; }
grep -q '^A:$' screen.txt || { echo 'Could not switch back to A:' >&2; exit 1; }
grep -aFq 'DRIVEB  TXT' /disks/b.img || { echo 'Copied file is absent from the B: image directory' >&2; exit 1; }
echo 'PASS: QEMU dual-floppy A:/B: selection, invalid-selection preservation, and COPY to B:'

# Two disks with the same format and descriptor byte. DISKSWAP.COM has a dirty
# sector and FAT for disk one when disk two replaces it. Flushing them would
# overwrite disk two's FAT and lose the clusters of KEEP.TXT.
fat() { perl /tools/tests/fat12.pl "$@"; }
printf 'FIRST DISK\r\n' >one.txt
printf 'OTHER DISK\r\n' >two.txt
head -c 5000 /dev/zero | tr '\0' K >keep.txt
fat one.img put SWAP.TXT one.txt
fat two.img put SWAP.TXT two.txt
fat two.img put KEEP.TXT keep.txt
nasm -f bin -o diskswap.com /tools/tests/diskswap.asm
fat swap-a.img put DISKSWAP.COM diskswap.com
rm -f poll.bin swap.bin
{
    wait_for 'Enter new date' || exit 1
    echo 'sendkey ret'
    wait_for 'Enter new time' || exit 1
    echo 'sendkey ret'
    wait_for '^A:$' || exit 1
    send_keys d i s k s w a p ret
    wait_for '^READY TO SWAP$' || exit 1
    echo 'change floppy1 /disks/two.img raw'
    sleep 1
    echo 'sendkey spc'
    wait_for '^(OTHER DISK|SWAP TEST FAILED)$' || exit 1
    wait_for '^A:$' || exit 1
    send_keys c o p y spc a shift-semicolon c o n f i g dot s y s spc b shift-semicolon n e w dot t x t ret
    wait_for '1 File' || exit 1
    echo stop
    echo 'pmemsave 0xb8000 4000 swap.bin'
    echo quit
} | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disks/swap-a.img,if=floppy,index=0,format=raw \
    -drive file=/disks/one.img,if=floppy,index=1,format=raw \
    -monitor stdio >swap.log
screen swap.bin >swap.txt
cat swap.txt
grep -q '^OTHER DISK$' swap.txt || { echo 'Replacement disk was not read' >&2; exit 1; }
fat two.img check || { echo 'Old FAT was written to the replacement disk' >&2; exit 1; }
fat two.img cat KEEP.TXT | cmp - keep.txt
fat two.img cat SWAP.TXT | cmp - two.txt
fat swap-a.img cat CONFIG.SYS >config.txt
fat two.img cat NEW.TXT | cmp - config.txt
echo 'PASS: same-format disk swap in B: discards the unwritten sector and FAT'

# The same swap with nothing unwritten. SWAP.TXT has the same cluster on both
# disks, so a sector kept from the old disk would show the old text. The second
# program makes the change line useless, which leaves only the FAT reread.
for disk in clean-a clean-one clean-two; do cp /source.img $disk.img; done
fat clean-one.img put SWAP.TXT one.txt
fat clean-two.img put SWAP.TXT two.txt
nasm -f bin -o swap.com /tools/tests/cleanswap.asm
nasm -f bin -DSTUCK -o stuck.com /tools/tests/cleanswap.asm
fat clean-a.img put SWAP.COM swap.com
fat clean-a.img put STUCK.COM stuck.com
rm -f poll.bin
{
    wait_for 'Enter new date' || exit 1
    echo 'sendkey ret'
    wait_for 'Enter new time' || exit 1
    echo 'sendkey ret'
    wait_for '^A:$' || exit 1
    send_keys s w a p ret
    wait_for '^READY TO SWAP$' || exit 1
    echo 'change floppy1 /disks/clean-two.img raw'
    sleep 1
    echo 'sendkey spc'
    wait_for '^SWAP DONE$' || exit 1
    wait_for '^A:$' || exit 1
    send_keys s t u c k ret
    for attempt in {1..60}; do
        wait_for '^READY TO SWAP$' || exit 1
        [[ $(grep -c '^READY TO SWAP$' screen.txt) -lt 2 ]] || break
    done
    echo 'change floppy1 /disks/clean-one.img raw'
    sleep 1
    echo 'sendkey spc'
    for attempt in {1..60}; do
        wait_for '^SWAP DONE$' || exit 1
        [[ $(grep -c '^SWAP DONE$' screen.txt) -lt 2 ]] || break
    done
    cp screen.txt swap-stuck.txt
    echo quit
} | timeout 240 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disks/clean-a.img,if=floppy,index=0,format=raw \
    -drive file=/disks/clean-one.img,if=floppy,index=1,format=raw \
    -monitor stdio >clean-swap.log
cat swap-stuck.txt
got=$(grep -E '^(FIRST DISK|OTHER DISK|READY TO SWAP|SWAP DONE|SWAP TEST FAILED)$' swap-stuck.txt)
want=$(printf '%s\n' 'FIRST DISK' 'READY TO SWAP' 'OTHER DISK' 'SWAP DONE' \
    'OTHER DISK' 'READY TO SWAP' 'FIRST DISK' 'SWAP DONE')
[[ $got == "$want" ]] || { echo 'A sector of the old disk was used after a swap' >&2; exit 1; }
echo 'PASS: a clean sector is reread after a swap, with and without a change line'

# Two disks with the same descriptor byte but different BIOS parameter blocks,
# on a drive with no change line. The root directory and the data area are at
# different sectors, so the old parameters cannot find the new disk's file.
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=224 -DMEDIA=0xF0 \
    -o bpb-one.img /tools/tests/blankfat.asm
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=2 -DFATSIZ=5 -DROOT=112 -DMEDIA=0xF0 \
    -o bpb-two.img /tools/tests/blankfat.asm
perl /tools/tests/fatdisk.pl add bpb-one.img SWAP.TXT one.txt
perl /tools/tests/fatdisk.pl add bpb-two.img SWAP.TXT two.txt
rm -f poll.bin
# Wait until line $1 has been printed $2 times.
wait_count() {
    for attempt in {1..60}; do
        wait_for "^$1\$" || return 1
        [[ $(grep -c "^$1\$" screen.txt) -lt $2 ]] || return 0
    done
    return 1
}
{
    wait_for 'Enter new date' || exit 1
    echo 'sendkey ret'
    wait_for 'Enter new time' || exit 1
    echo 'sendkey ret'
    wait_for '^A:$' || exit 1
    run=0
    for disk in two one; do
        run=$((run + 1))
        send_keys s t u c k ret
        wait_count 'READY TO SWAP' $run || exit 1
        echo "change floppy1 /disks/bpb-$disk.img raw"
        sleep 1
        echo 'sendkey spc'
        wait_count 'SWAP DONE' $run || exit 1
        sleep 1
    done
    cp screen.txt swap-bpb.txt
    echo quit
} | timeout 240 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disks/clean-a.img,if=floppy,index=0,format=raw \
    -drive file=/disks/bpb-one.img,if=floppy,index=1,format=raw \
    -monitor stdio >bpb-swap.log
cat swap-bpb.txt
got=$(grep -E '^(FIRST DISK|OTHER DISK|READY TO SWAP|SWAP DONE|SWAP TEST FAILED)$' swap-bpb.txt)
[[ $got == "$want" ]] || { echo 'Old disk parameters were used after a swap' >&2; exit 1; }
echo 'PASS: a swap to a disk with another BIOS parameter block is found without a change line'
EOF
