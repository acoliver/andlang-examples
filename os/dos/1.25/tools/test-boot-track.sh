#!/bin/bash
# Boot with a BIOS that refuses transfers running past the end of a track.
# SeaBIOS continues them on the next head, but a PC BIOS returns error 04h.
# BOOT_SOURCE selects another boot sector to test.
set -eu
cd "$(dirname "$0")/.."
image=$PWD/build/dos125.img
boot=${BOOT_SOURCE:-boot/boot.asm}
[[ -f $image ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
rm -rf build/boot-track-test
mkdir -p build/boot-track-test
cp "$boot" build/boot-track-test/boot.asm
docker run --rm -i --platform linux/amd64 -v "$image:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" -v "$PWD/build/boot-track-test:/results" \
    -w /results qemutest:x86 bash -eu <<'DOCKER'
source /tools/tests/qemu-vga.sh
nasm -f bin -o boot.bin boot.asm
nasm -f bin -o trackend.bin /tools/tests/trackend.asm
cp /source.img test.img
# patch FILE SECTOR: install a boot sector's code, keeping the image's BPB.
patch() {
    dd if=/source.img of=test.img bs=1 count=62 seek=$(($2 * 512)) conv=notrunc status=none
    dd if="$1" of=test.img bs=1 skip=62 count=450 seek=$(($2 * 512 + 62)) conv=notrunc status=none
}
patch trackend.bin 0
patch boot.bin 2879
{
    vga_wait 'AndLang COMMAND' banner 30
    vga_wait 'Enter new date:' date 20 present
    vga_line ret
    vga_wait 'Enter new time:' time 20 present
    vga_line ret
    vga_wait_prompt prompt 20
    vga_line d i r
    vga_wait 'File(s)' listing 20
    printf '%s\n' "$VGA_LAST_TEXT" >screen.txt
    echo quit
} | timeout 120 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
cat screen.txt
grep -q '^COMMAND  COM ' screen.txt || { echo 'DIR did not list COMMAND.COM' >&2; exit 1; }
DOCKER
echo 'PASS: the image boots and lists files when the BIOS refuses transfers past the track end'
