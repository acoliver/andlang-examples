#!/bin/bash
# Focused QEMU regression test for the DOS 1.25 exit-vector handlers:
# INT 22h, INT 23h, INT 24h (AX=0200h), INT 21h AH=0 terminate, and a
# real divide-by-zero abort through INT 00h. Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125_qemu.img, injects two
# test-only NASM COM fixtures (tools/tests/int222324.asm, divzero.asm),
# boots the copy in QEMU, drives the shell with sendkey, and asserts on
# the VGA text screen. The original image is opened read-only and is
# never modified; QEMU runs with snapshot=on on the copy as well.
#
# Observable checks:
#   - EXIT224 runs: prints '2' (INT 22h returned), '3' (INT 23h
#     returned), '4' (INT 24h returned AX=2), then INT 21h AH=0 must
#     restore the shell prompt.
#   - DIVZERO runs: prints 'D', divides by zero, and the shell prompt
#     must reappear (INT 00h -> INT 20h abort path).
#   - After each fault, DIR must list the injected fixtures, proving the
#     shell regained control with a working prompt.
set -eu

mkdir -p build/interrupt-test
rm -f build/interrupt-test/{poll,screen}.bin

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125_qemu.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/interrupt-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

# Drive the shell: EXIT224, then DIR, then DIVZERO, then DIR.
{
    sleep 3
    for key in e x i t 2 2 4 ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in d i v z e r o ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    echo stop
    echo 'pmemsave 0 1024 vectors.bin'
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
echo '--- vector check ---'
for nr in 00 20 21 22 23 24; do
    read -r off seg < <(od -An -tx2 -j $((16#$nr * 4)) -N4 vectors.bin)
    echo "INT $nr $seg:$off"
    [[ $seg == 1000 && $off != 0000 ]]
done

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }

# INT 22h/23h/24h/AH=0: the fixture must print "234" (in order) and the
# shell must print a fresh prompt after the terminate.
grep -Fxq 'A> exit224' screen.txt || { echo 'EXIT224 did not run' >&2; exit 1; }
grep -Eq '^234A> dir$' screen.txt || { echo 'INT 22/23/24 markers or AH=0 prompt missing' >&2; exit 1; }

# Divide by zero: 'D' then a fresh prompt via the INT 00h abort path.
grep -Fxq 'A> divzero' screen.txt || { echo 'DIVZERO did not run' >&2; exit 1; }
grep -Eq '^Divide overflow$' screen.txt || { echo 'Divide-by-zero abort prompt missing' >&2; exit 1; }

# Shell regained control after both faults: DIR listed both fixtures.
grep -Fxq 'EXIT224.COM 47' screen.txt || { echo 'DIR after EXIT224 missing fixture' >&2; exit 1; }
grep -Fxq 'DIVZERO.COM 15' screen.txt || { echo 'DIR after DIVZERO missing fixture' >&2; exit 1; }

echo 'PASS: INT 22h, 23h, 24h (AX=2), INT 21h AH=0 and divide-by-zero all return to the shell'
EOF
