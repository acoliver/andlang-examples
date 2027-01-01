#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(cd ../../../.. && pwd)
src=${DOS125_SRC:-$root/msdos-ref/v1.25/source}
OW=${OW:-$root/dos-port}
out=$PWD/build/ref125
mkdir -p "$out"
docker run --rm --platform linux/amd64 \
    -v "$OW:/ow:ro" \
    -v "$src:/src:ro" \
    -v "$PWD/tools/ref125:/adapter:ro" \
    -v "$PWD/tools/tests:/shared:ro" \
    -v "$out:/out" -w /tmp ubuntu:22.04 bash -euc '
    perl /adapter/assemble.pl /src /out/adapted
    cd /out/adapted
    export WATCOM=/ow PATH=/ow/binl:$PATH
    wasm -0 -zcm=masm -zq -fo=kernel.obj STDDOS.ASM
    wlink format raw bin name MSDOS.SYS file kernel.obj option map=MSDOS.map,quiet
    [[ $(wc -c < MSDOS.SYS) -le 13312 ]]
    grep -qi 'BIOSSEG.*60H' MSDOS.ASM
    cp MSDOS.SYS MSDOS.map /out/
'
sha256sum "$out/MSDOS.SYS" "$out/MSDOS.map"
