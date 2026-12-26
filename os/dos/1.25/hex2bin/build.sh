#!/bin/bash
# Build the standalone AndLang HEX2BIN.COM for MS-DOS 1.25.
# Run from anywhere; produces ../build/hex2bin/HEX2BIN.COM
# relative to this script's directory
# (os/dos/1.25/build/hex2bin/HEX2BIN.COM).
#
# The converter is a plain DOS COM: the generated C is compiled
# with OpenWatcom in the tiny (-0) model with stack checks
# disabled (-s) and no default library (-zl), then linked with
# `wlink format dos com` against clibs.lib for the runtime
# helpers it actually needs (int86x and the 32-bit division
# routines) but WITHOUT the C library startup. The C library
# startup (clibs cstart) assumes an EXE-style image; its
# segment relocations are invalid in a .COM (W1019) and it does
# not boot, so entry is provided by src/startup.asm: a small
# 8086 stub at ORG 100h that sets CS=DS=ES=SS, calls main_, and
# terminates with INT 20h. The startup object is linked first
# and `option start=` pins the entry to it. The stub also
# defines `_cstart_` and `__acrtused`, the two marker symbols
# wcc emits for a unit defining `main`, so the linker never
# pulls the CRT startup object to satisfy them. No binary
# patches and no Python are involved.
#
# Budget: the converter's DGROUP (code, the 32 KiB output
# buffer and the 1024-byte record buffer) fits in 72 KiB, so
# the link is held to 73728 bytes. startup.asm sets SP=6000h;
# the buffers sit below that, so the stack grows down from
# 0x6000 without reaching the statics.
set -eu
cd "$(dirname "$0")"
root=$(cd ../../../../.. && pwd)
if [ -z "${ANDLANG:-}" ]; then
    if [ -x "$root/andlang/target/debug/andlang" ]; then
        ANDLANG=$root/andlang/target/debug/andlang
    else
        ANDLANG=andlang
    fi
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-/tmp/andlang-cache}
OW=${OW:-$root/dos-port}
mkdir -p ../build/hex2bin
"$ANDLANG" emit-c --kernel src/main.and -o ../build/hex2bin/hex2bin.c
cp src/startup.asm ../build/hex2bin/startup.asm
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    (cd ../build/hex2bin && \
        wcc -0 -ox -os -ms -s -zl -zq -fo=hex2bin.obj hex2bin.c && \
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm && \
        wlink format dos com name HEX2BIN.COM file startup.obj,hex2bin.obj \
            libpath "$OW/lib286/dos" lib clibs \
            option start=start,map=HEX2BIN.map,quiet)
else
    docker run --rm --platform linux/amd64 \
        -v "$PWD/../build/hex2bin:/build" -v "$OW:/ow:ro" -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/ow PATH=/ow/binl:$PATH
        wcc -0 -ox -os -ms -s -zl -zq -fo=hex2bin.obj hex2bin.c
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm
        wlink format dos com name HEX2BIN.COM file startup.obj,hex2bin.obj \
            libpath /ow/lib286/dos lib clibs \
            option start=start,map=HEX2BIN.map,quiet'
fi
size=$(wc -c < ../build/hex2bin/HEX2BIN.COM)
echo "HEX2BIN.COM: $size bytes"
if [ "$size" -gt 73728 ]; then
    echo "error: HEX2BIN.COM exceeds the 73728 byte budget" >&2
    exit 1
fi
sha256sum ../build/hex2bin/HEX2BIN.COM
grep -E 'Entry point|Warning!|W1019' ../build/hex2bin/HEX2BIN.map || true
