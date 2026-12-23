#!/bin/bash
# Build the standalone AndLang COMMAND.COM for MS-DOS 1.25.
# Run from os/dos/1.25. Produces build/command/COMMAND.COM.
#
# The shell is a plain DOS COM: the generated C is compiled with
# OpenWatcom in the tiny (-0) model with stack checks disabled (-s)
# and no default library (-zl), then linked with `wlink format dos
# com` against the Watcom library for the runtime helpers it actually
# needs (int86x, segread, and the 32-bit division routines) but
# WITHOUT the C library startup. The C library startup (clibs
# cstart) assumes an EXE-style image; its segment relocations are
# invalid in a .COM (W1019) and it does not boot, so entry is
# provided by command/src/startup.asm: a small 8086 stub at ORG 100h
# that sets CS=DS=ES=SS, clears the direction flag, calls main_, and
# terminates with INT 20h. The startup object is linked first and
# `option start=` pins the entry to it. The stub also defines
# `_cstart_` and `__acrtused`, the two marker symbols wcc emits for
# a unit defining `main`, so the linker never pulls the CRT
# startup object to satisfy them. No binary patches and no Python
# are involved.
#
# The image must fit the allocation test-reference.sh installs it
# at (sector 26, size field at byte 1628); the script fails if
# COMMAND.COM exceeds that. The shell is padded to 4097 bytes
# (one byte past the PSP-relative load size the loader expects
# for a full first cluster) when needed, keeping the allocation
# valid for the five-cluster allocation.
#
# Check the linked size before installing the shell.
set -eu
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
if [ -z "${ANDLANG:-}" ]; then
    ANDLANG=andlang
    if [ -x "$root/andlang/target/debug/andlang" ]; then
        ANDLANG=$root/andlang/target/debug/andlang
    fi
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-/tmp/andlang-cache}
OW=${OW:-$root/dos-port}
mkdir -p build/command
"$ANDLANG" emit-c --kernel command/src/main.and -o build/command/command.c
cp command/src/startup.asm build/command/startup.asm
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    (cd build/command && \
        wcc -0 -ox -os -ms -s -zl -zq -fo=command.obj command.c && \
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm && \
        wlink format dos com name COMMAND.COM file startup.obj,command.obj \
            libpath "$OW/lib286/dos" lib clibs \
            option start=start,map=COMMAND.map,quiet)
else
    docker run --rm --platform linux/amd64 \
        -v "$PWD/build/command:/build" -v "$OW:/ow:ro" -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/ow PATH=/ow/binl:$PATH
        wcc -0 -ox -os -ms -s -zl -zq -fo=command.obj command.c
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm
        wlink format dos com name COMMAND.COM file startup.obj,command.obj \
            libpath /ow/lib286/dos lib clibs \
            option start=start,map=COMMAND.map,quiet'
fi
size=$(wc -c < build/command/COMMAND.COM)
echo "COMMAND.COM: $size bytes"
if [ "$size" -gt 20480 ]; then
    echo "error: COMMAND.COM exceeds the 20480 byte budget" >&2
    exit 1
fi
if [ "$size" -lt 4097 ]; then
    # Pad with zeros to 4097 bytes: a full first cluster plus one
    # byte, so the loader's 5120-byte allocation is comfortably
    # covered without touching the executable bytes.
    truncate -s 4097 build/command/COMMAND.COM
    echo "padded COMMAND.COM to 4097 bytes"
fi
sha256sum build/command/COMMAND.COM
grep -E 'Entry point|Warning!|W1019' build/command/COMMAND.map || true
