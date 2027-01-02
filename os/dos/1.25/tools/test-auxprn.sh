#!/bin/bash
# Focused QEMU regression test for the DOS 1.25 INT 21h character
# device services: AH=03h READER, AH=04h PUNCH, AH=05h LIST and
# AH=2Eh VERIFY. Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125_qemu.img, injects
# the test-only NASM COM fixture (tools/tests/auxprn.asm), boots the
# copy in QEMU with a serial port and a parallel port, drives the
# shell with sendkey, and asserts on the VGA text screen plus the
# captured port bytes. The original image is opened read-only and is
# never modified; QEMU runs with snapshot=on on the copy as well.
#
# Port wiring:
#   - COM1 is a single socket chardev (serial.sock in the results
#     dir). A Python harness connects, reads the PUNCH pattern,
#     writes 'Q' back, and saves everything it received to
#     serial-out.bin. Two separate -serial chardevs would land on
#     COM1 and COM2, but aux_in reads port 0 only.
#   - LPT1 is a file chardev (parallel-out.bin).
#
# Observable checks:
#   - PUNCH writes exactly 'AUXPAT' to the serial port
#     (AH=04h -> BIOS int 14h ah=1).
#   - LIST writes exactly 'PRNPAT' to the parallel port
#     (AH=05h -> BIOS int 17h ah=0).
#   - AH=2Eh AL=1 then AL=0 are accepted and the fixture proceeds.
#   - READER blocks on the BIOS int 14h ah=2 read until the harness
#     writes 'Q'; the fixture then prints 'Q' on the VGA screen. A
#     wrong or immediate read prints '?' instead, and a hang never
#     reaches the marker.
#   - After the terminate, DIR must list AUXPRN.COM, proving the
#     shell regained control with a working prompt.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125_qemu.img ]]; then
    echo 'error: build/dos125_qemu.img missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/auxprn-test
rm -f build/auxprn-test/{poll,screen}.bin

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125_qemu.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/auxprn-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-auxprn.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

rm -f serial.sock serial-out.bin parallel-out.bin

# Serial harness: connect to the COM1 socket, wait for the PUNCH
# pattern, write 'Q' so the READER call returns, then save all bytes
# received to serial-out.bin.
python3 - <<'PY' &
import socket, time
deadline = time.time() + 25
sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
while True:
    try:
        sock.connect('serial.sock')
        break
    except OSError:
        if time.time() > deadline:
            raise SystemExit('could not connect to serial.sock')
        time.sleep(0.2)
sock.settimeout(0.5)
received = b''
sent_q = False
while time.time() < deadline:
    try:
        chunk = sock.recv(256)
    except socket.timeout:
        if sent_q and received == b'AUXPAT':
            break
        continue
    if not chunk:
        break
    received += chunk
    if not sent_q and received == b'AUXPAT':
        sock.sendall(b'Q')
        sent_q = True
if received != b'AUXPAT':
    raise SystemExit('serial received %r, expected AUXPAT' % received)
with open('serial-out.bin', 'wb') as f:
    f.write(received)
PY
harness_pid=$!

# Monitor driver: boot, launch AUXPRN, wait for the harness to feed
# 'Q' and the fixture to terminate, then type DIR and scrape.
{
    sleep 3
    for key in a u x p r n ret; do echo "sendkey $key"; sleep .2; done
    sleep 6
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    echo stop
    echo 'pmemsave 0 1024 vectors.bin'
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 30 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on \
    -chardev socket,path=serial.sock,server=on,wait=off,id=ser -serial chardev:ser \
    -chardev file,path=parallel-out.bin,id=parout -parallel chardev:parout \
    -monitor stdio > monitor.log
wait $harness_pid

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
echo '--- serial output file ---'
od -An -tx1 -v serial-out.bin 2>/dev/null || echo '(missing)'
echo '--- parallel output file ---'
od -An -tx1 -v parallel-out.bin 2>/dev/null || echo '(missing)'
echo '--- vectors ---'
for nr in 00 20 21 22 23 24; do
    read -r off seg < <(od -An -tx2 -j $((16#$nr * 4)) -N4 vectors.bin)
    echo "INT $nr $seg:$off"
    [[ $seg == 0060 && $off != 0000 ]]
done

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }

# PUNCH: the serial output file must be exactly 'AUXPAT'.
[[ $(cat serial-out.bin) == 'AUXPAT' ]] || { echo 'PUNCH output is not exactly AUXPAT' >&2; exit 1; }
# LIST: the parallel output file must be exactly 'PRNPAT'.
[[ $(cat parallel-out.bin) == 'PRNPAT' ]] || { echo 'LIST output is not exactly PRNPAT' >&2; exit 1; }
# READER: 'Q' glued to the next prompt, then a fresh prompt.
grep -Fxq 'A> auxprn' screen.txt || { echo 'AUXPRN did not run' >&2; exit 1; }
grep -Eq '^QA> dir$' screen.txt || { echo 'READER did not return Q, or terminate prompt missing' >&2; exit 1; }
grep -Eq '^AUXPRN\.COM [1-9][0-9]*$' screen.txt || { echo 'DIR after AUXPRN missing fixture' >&2; exit 1; }

echo 'PASS: INT 21h AH=03h READER, 04h PUNCH, 05h LIST and 2Eh VERIFY dispatch to the BIOS helpers; serial file is AUXPAT, parallel file is PRNPAT, READER returned Q, and the shell regained control'
EOF
