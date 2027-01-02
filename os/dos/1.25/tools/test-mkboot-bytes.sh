#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to a self-hosted compiler}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export ANDLANG_CACHE_DIR="$tmp/cache"
"$ANDLANG" build tools/mkboot.and -o "$tmp/mkboot"
python3 - "$tmp" <<'PY'
from pathlib import Path
from subprocess import run
import sys

p = Path(sys.argv[1])
for name, size in [('k', 2049), ('b', 512), ('c', 1025), ('t', 3073)]:
    (p / name).write_bytes(bytes(i % 256 for i in range(size)))
for extra in [[], ['c'], ['c','t','TOOL']]:
    run(['./mkboot','k','b','disk.img',*extra], cwd=p, check=True)
    image = (p / 'disk.img').read_bytes()
    assert len(image) == 2880*512 and image[510:512] == b'\x55\xaa'
    assert image[62:510] == (p/'b').read_bytes()[62:510]
    fat = image[512:5120]
    assert fat == image[5120:9728] and fat[:3] == b'\xf0\xff\xff'
    root = image[9728:16896]
    live = set()
    files = {}
    for i in range(0,len(root),32):
        entry = root[i:i+32]
        if not entry[0]: break
        c = int.from_bytes(entry[26:28],'little')
        size = int.from_bytes(entry[28:32],'little')
        data = bytearray()
        while 2 <= c < 0xff8:
            assert c <= 1424 and c not in live
            live.add(c)
            start = 16896+(c-2)*1024
            data.extend(image[start:start+1024])
            off = c*3//2
            c = (int.from_bytes(fat[off:off+2],'little') >> (4*(c%2))) & 4095
        assert (size == 0 and c == 0) or c >= 0xff8
        assert len(data) == ((size+1023)//1024)*1024
        files[entry[:11]] = data[:size]
    assert files[b'DOS125  COM'] == (p/'k').read_bytes()
    assert files[b'COMMAND COM'] == ((p/'c').read_bytes() if extra else b'')
    if len(extra)>1: assert files[b'TOOL    COM'] == (p/'t').read_bytes()
(p/'largest').write_bytes(bytes(46*1024))
run(['./mkboot','largest','b','largest.img'],cwd=p,check=True)
(p/'large').write_bytes(bytes(46*1024+1))
bad = run(['./mkboot','large','b','bad.img'],cwd=p,capture_output=True)
assert bad.returncode != 0 and not (p/'bad.img').exists()
PY
