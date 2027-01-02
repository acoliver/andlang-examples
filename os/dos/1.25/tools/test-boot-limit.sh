#!/bin/bash
# Exercise the last legal load and a chain that would overwrite the engine.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/boot-limit
python3 -B - <<'PY'
from pathlib import Path
import sys
sys.path.insert(0, 'tools')
import mkboot

out = Path('build/boot-limit')
kernel = out / 'kernel'
kernel.write_bytes(Path('build/dos125.com').read_bytes().ljust(46*1024, b'\0'))
mkboot.build(kernel, out / 'full.img')
image = bytearray((out / 'full.img').read_bytes())
# Last cluster 47 links back to the first. Keep the directory size valid.
for start in (512, 5120):
    mkboot.fat12_entry(memoryview(image)[start:], 47, 2)
(out / 'loop.img').write_bytes(image)
kernel.write_bytes(bytes(46*1024+1))
try:
    mkboot.build(kernel, out / 'oversize.img')
except SystemExit as e:
    assert str(e) == 'kernel exceeds 46 clusters'
else:
    raise AssertionError('oversized kernel accepted')
PY
docker run --rm -i --platform linux/amd64 -v "$PWD/build/boot-limit:/results" \
    -w /results qemutest:x86 bash -eu <<'GUEST'
for name in full loop; do
    {
        sleep 4
        echo stop
        echo 'info registers'
        echo 'pmemsave 0 65536 low.bin'
        echo 'pmemsave 0xb8000 4000 screen.bin'
        echo quit
    } | timeout 20 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
        -drive file=$name.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
    if [[ $name == full ]]; then
        perl -0777 -ne 's/(.)./$1/gs; die "missing prompt" unless /DOS 1\.25 kernel .*A>/' screen.bin
    else
        # disk_error is the EB FE spin in the relocated copy, CS=0.
        grep -q '^CS =0000 ' monitor.log
        ip=$(sed -n 's/^EIP=\([0-9a-f]*\) .*/\1/p' monitor.log)
        (( 16#$ip >= 0xc000 && 16#$ip < 0xc200 ))
        [[ $(od -An -tx2 -j $((16#$ip)) -N2 low.bin | tr -d ' ') == feeb ]]
    fi
done
GUEST
echo 'PASS: 46 clusters boot, a looping chain stops inside the relocated loader'
