#!/bin/bash
# Build the AndLang COMMAND.COM for MS-DOS 1.25.
# Run from os/dos/1.25. Produces build/command/COMMAND.COM.
#
# COMMAND.COM is two tiny-model COM images: the resident part, which stays in
# memory under programs, and the transient part, which programs may overwrite.
# Both use their own entry stub instead of the Watcom C startup, whose segment
# relocations are invalid in a .COM. tools/link-command.sh joins them.
#
# W1019 (segment relocation) audit: each @interrupt handler carries one
# prologue relocation from the compiler that wlink cannot apply in a .COM.
# The handlers restore DS from CS before touching any static, so exactly
# three are expected in the resident part and none in the transient part.
set -eu
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
dos_project=$PWD
. "$dos_project/tools/compiler.sh"
OW=${OW:-$root/dos-port}
mkdir -p build/command
emit_dos_c command/src/main.and build/command/command.c
emit_dos_c command/src/resident.and build/command/resident.c
cp command/src/startup.asm build/command/startup.asm
cp command/src/resident.asm build/command/entry.asm
cp tools/link-command.sh build/command/link-command.sh
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    (cd build/command && bash link-command.sh "$OW/lib286/dos")
else
    docker run --rm --platform linux/amd64 \
        -v "$PWD/build/command:/build" -v "$OW:/ow:ro" -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/ow PATH=/ow/binl:$PATH
        bash link-command.sh /ow/lib286/dos'
fi
. build/command/command.layout
echo "resident: $RES_SIZE bytes, transient: $TRANS_SIZE bytes"
if [ "$RES_SIZE" -gt 5120 ]; then
    echo "error: the resident part exceeds 5120 bytes" >&2
    exit 1
fi
size=$(wc -c < build/command/COMMAND.COM)
echo "COMMAND.COM: $size bytes"
if [ "$size" -gt 20480 ]; then
    echo "error: COMMAND.COM exceeds the 20480 byte budget" >&2
    exit 1
fi
sha256sum build/command/COMMAND.COM
w1019() { grep -c W1019 "build/command/$1.map" || true; }
if [ "$(w1019 res)" -ne 3 ] || [ "$(w1019 trans)" -ne 0 ]; then
    echo "error: expected W1019 only for the three resident @interrupt prologues" >&2
    exit 1
fi
