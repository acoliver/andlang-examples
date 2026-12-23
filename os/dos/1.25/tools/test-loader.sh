#!/bin/bash
# Focused QEMU regression test for the DOS 1.25 COM loader: a fragmented,
# multi-cluster COM program whose code sits at the very end of the file.
# Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125_qemu.img, injects a
# test-only NASM fixture (tools/tests/frag.asm via
# tools/tests/inject-loader.sh), boots the copy in QEMU, drives the
# shell with sendkey, and asserts on the VGA text screen. The original
# image is opened read-only and is never modified; QEMU runs with
# snapshot=on on the copy as well.
#
# FRAG.COM is 3071 bytes on a fragmented chain 80 -> 85 -> 82: two
# full clusters plus a partial third cluster, with 3057 bytes of NOP
# padding and the code (print 'L', print 'Q', INT 20h) in the last
# 14 bytes. A loader that reads only the first 128-byte FCB record,
# assumes sequential clusters, or drops the partial final record cannot
# reach that code. Passing looks like "LQA> " on the screen.
#
# Observable checks:
#   - FRAG runs: 'L' then 'Q' print through INT 21h AH=02, then INT 20h
#     returns the shell prompt.
#   - DIR lists FRAG.COM 3071, proving the directory entry and size
#     were written on the existing geometry.
#   - INT 21h vector still points at the kernel (1000:nonzero).
set -eu

mkdir -p build/loader-test

docker run --rm -i --platform linux/amd64 \
    -e TEST_RDBLK="${TEST_RDBLK:-0}" \
    -v "$PWD/build/dos125_qemu.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/loader-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-loader.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

# Drive the shell: FRAG, then DIR.
{
    # Wait for the initial prompt before sending the first key.
    for attempt in {1..30}; do
        echo "pmemsave 0xb80a0 4 prompt-$attempt.bin"
        sleep .3
        if [[ -s prompt-$attempt.bin ]] && [[ $(od -An -tx1 prompt-$attempt.bin) == *'41 07 3e 07'* ]]; then
            break
        fi
    done
    for key in f r a g ret; do echo "sendkey $key"; sleep .2; done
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
read -r off seg < <(od -An -tx2 -j $((0x21 * 4)) -N4 vectors.bin)
echo "INT 21 $seg:$off"
[[ $seg == 1000 && $off != 0000 ]]

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }

# FRAG must have run: its echo line, then the markers L and Q printed
# through INT 21h AH=02, then a fresh prompt from INT 20h.
grep -Fxq 'A> FRAG' screen.txt || { echo 'FRAG did not run' >&2; exit 1; }
grep -Eq '^LQA> DIR$' screen.txt || { echo 'FRAG marker or INT 20h prompt missing' >&2; exit 1; }

# The shell regained control and DIR lists the injected fixture with the
# exact partial-final-record size.
grep -Fxq 'FRAG.COM 3071' screen.txt || { echo 'DIR missing FRAG.COM 3071' >&2; exit 1; }

echo 'PASS: fragmented multi-cluster FRAG.COM printed LQ and returned via INT 20h'
EOF
