#!/bin/bash
# Durable QEMU regression for DOS 1.25 named character devices
# (NUL, CON, AUX, PRN, LST, COM1, LPT1) through FCB I/O:
# AH=16h CREATE, AH=0Fh OPEN, AH=14h/15h sequential read/write,
# AH=10h CLOSE, AH=23h FILESIZE, AH=11h/12h search,
# AH=21h/22h random read/write, AH=27h/28h block read/write.
# Run from os/dos/1.25.
#
# Builds a temporary copy of build/dos125.img, injects the
# test-only NASM COM fixture (tools/tests/devices.asm) at
# cluster 80 / root slot 5, boots the copy in QEMU with a
# serial port (COM1) and a parallel port (LPT1), drives the
# shell with sendkey, and asserts on the VGA text screen plus
# the captured port bytes. The original image is opened
# read-only and never modified.
#
# Port wiring:
#   - COM1 is a pipe chardev (serial.in/serial.out). The harness
#     polls the captured serial-out.bin for the AUX pattern and
#     feeds 'A' then Ctrl-Z once it appears, so the AUX read
#     returns a partial record.
#   - LPT1 is a file chardev (parallel-out.bin).
#
# Expected port bytes:
#   serial:   AUXOUT A (injected) COMPAT -> file "AUXOUTCOMPAT"
#             (the 'A' is input, not output; the file holds
#             only what the fixture wrote)
#   parallel: PRNPATLPTPATLSTPAT concatenated
#
# Observable checks:
#   - Fixture prints DEV-PASS and never DEV-FAIL.
#   - Screen contains CONOUT (CON sequential write).
#   - Serial file is exactly "AUXOUTCOMPAT".
#   - Parallel file is exactly "PRNPATLPTPAT LSTPAT".
#   - After terminate, DIR lists DEVICES.COM.
set -eu
cd "$(dirname "$0")/.."

image=build/dos125.img
[[ -f "$image" ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
mkdir -p build/devices-test
rm -f build/devices-test/{poll,screen}.bin

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/$image:/source.img:ro" -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/devices-test:/out" \
    -w /out qemutest:x86 bash -eu <<'EOF'
cp /source.img test.img
nasm -f bin -o DEVICES.COM /tools/tests/devices.asm
size=$(wc -c <DEVICES.COM)
((size <= 2048)) || { echo "fixture too large: $size" >&2; exit 1; }
# Clusters 80 and 81 are free in the shipped image. Chain
# 80 -> 81 -> EOC and add a directory entry to the
# disposable image only. Cluster 80 starts at sector
# 33 + (80-2) = 111; a 512-byte write at byte offset
# 33*512 + 78*1024 = sector 189 covers both clusters.
for base in 512 5120; do
    # FAT12 pair for clusters 80,81: 80 -> 81, 81 -> EOC (0xFFF).
    # Byte 120 = 0x51 (cluster 80 low byte); byte 121 low nibble
    # 0x0 is cluster 80's top nibble and high nibble 0xF is
    # cluster 81's low nibble; byte 122 = 0xFF (cluster 81 high
    # byte).
    printf '\x51\xf0\xff' | dd of=test.img bs=1 seek=$((base+80*3/2)) conv=notrunc status=none
done
dd if=DEVICES.COM of=test.img bs=512 seek=189 conv=notrunc status=none
printf 'DEVICES COM\x20' | dd of=test.img bs=1 seek=$((19*512+160)) conv=notrunc status=none
printf '\0%.0s' {1..14} | dd of=test.img bs=1 seek=$((19*512+160+12)) conv=notrunc status=none
printf '\x50\x00' | dd of=test.img bs=1 seek=$((19*512+160+26)) conv=notrunc status=none
printf "$(printf '\\x%02x\\x%02x' $((size & 255)) $((size >> 8)))" | dd of=test.img bs=1 seek=$((19*512+160+28)) conv=notrunc status=none

rm -f serial.in serial.out serial-out.bin parallel-out.bin
mkfifo serial.in serial.out

# Capture serial output through the shell's named-pipe reader.
# stdbuf -o0 flushes each byte as it arrives so the input feeder
# below can observe the AUX write immediately instead of waiting
# for tr's stdio buffer to fill.
stdbuf -o0 tr -d '\032' <serial.out >serial-out.bin &
serial_output_pid=$!
# Feed input only once the AUX write has actually appeared on the
# wire. A fixed sleep races the BIOS serial read: too early and the
# bytes sit unread in the UART FIFO, too late and the fixture is
# still blocked in aux_in when the monitor quits. Polling the
# capture file is the real event; the deadline just keeps a hung
# fixture from hanging the harness forever.
(
    deadline=$((SECONDS + 25))
    while ! grep -q AUXOUT serial-out.bin 2>/dev/null; do
        if (( SECONDS >= deadline )); then exit 1; fi
        sleep 0.2
    done
    printf 'A\032' >serial.in
) &
serial_input_pid=$!



{
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 date-$attempt.bin"
        sleep .3
        if [[ -s date-$attempt.bin ]] && od -An -v -tu1 date-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new date:'; then break; fi
    done
    echo 'sendkey ret'
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 time-$attempt.bin"
        sleep .3
        if [[ -s time-$attempt.bin ]] && od -An -v -tu1 time-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new time:'; then break; fi
    done
    echo 'sendkey ret'
    sleep 1
    for key in d e v i c e s ret; do echo "sendkey $key"; sleep .2; done
    sleep 5
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 35 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on \
    -chardev pipe,path=serial,id=ser -serial chardev:ser \
    -chardev file,path=parallel-out.bin,id=parout -parallel chardev:parout \
    -monitor stdio > monitor.log
kill "$serial_output_pid" 2>/dev/null || true
wait "$serial_output_pid" 2>/dev/null || true
wait "$serial_input_pid" || echo 'AUXOUT never reached the serial port' >&2

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
echo '--- serial output file ---'
od -An -tx1 -v serial-out.bin 2>/dev/null || echo '(missing)'
echo '--- parallel output file ---'
od -An -tx1 -v parallel-out.bin 2>/dev/null || echo '(missing)'

grep -Fq 'DEV-PASS' screen.txt || { echo 'device fixture did not pass' >&2; grep -Fq 'DEV-FAIL' screen.txt && exit 1; exit 1; }
grep -Fq 'CONOUT' screen.txt || { echo 'CON sequential write missing from screen' >&2; exit 1; }
[[ $(cat serial-out.bin) == 'AUXOUTCOMPAT' ]] || { echo 'serial output is not exactly AUXOUTCOMPAT' >&2; exit 1; }
[[ $(cat parallel-out.bin) == 'PRNPATLPTPATLSTPAT' ]] || { echo 'parallel output is not exactly PRNPATLPTPATLSTPAT' >&2; exit 1; }
grep -Eq '^DEVICES  COM +[1-9][0-9]*$' screen.txt || { echo 'DIR after DEVICES missing fixture' >&2; exit 1; }

# The device operations must not have created any directory
# entries: the root directory should still have exactly the
# shipped files (kernel, COMMAND, CONFIG, STARTUP, HELLO,
# DEVICES) and no NUL/CON/AUX/PRN/LST/COM1/LPT1 entries.
for dev in NUL CON AUX PRN LST COM1 LPT1; do
    if grep -Eq "^$dev[[:space:]]" screen.txt; then
        echo "device name $dev appeared as a directory entry" >&2
        exit 1
    fi
done
echo 'PASS: NUL/CON/AUX/PRN/LST/COM1/LPT1 FCB open/create/read/write/close, FILESIZE RR=0, search first/next, block and random I/O; serial=AUXOUTCOMPAT, parallel=PRNPATLPTPATLSTPAT, no disk entries created'
EOF
