#!/bin/bash
# Build the standalone AndLang ASM.COM for MS-DOS 1.25.
# Run from anywhere; produces ../build/asm/ASM.COM relative to
# this script's directory (os/dos/1.25/build/asm/ASM.COM).
#
# The assembler is a plain DOS COM: the generated C is compiled
# with OpenWatcom in the tiny (-0) model with stack checks
# disabled (-s) and no default library (-zl), then linked with
# `wlink format dos com` against clibs.lib for the runtime
# helpers it actually needs (int86x and the 32-bit division
# routines) but WITHOUT the C library startup. The C library
# startup (clibs cstart) assumes an EXE-style image; its
# segment relocations are invalid in a .COM (W1019) and it does
# not boot, so entry is provided by src/startup.asm: a small
# 8086 stub at ORG 100h that sets CS=DS=ES=SS and SP=fffeh,
# calls main_, and terminates with INT 20h. The startup object
# is linked first and `option start=` pins the entry to it.
# The stub also defines `_cstart_` and `__acrtused`, the two
# marker symbols wcc emits for a unit defining `main`, so the
# linker never pulls the CRT startup object to satisfy them.
# No binary patches and no Python are involved.
#
# Budget: the assembler's DGROUP (code, 32 KiB source buffer,
# 32 KiB output buffers and the symbol table) fits in 72 KiB,
# so the link is held to 28672 bytes. startup.asm sets
# SP=fffeh; the buffers sit below that, so the stack grows
# down from 0xfffe without reaching the statics.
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
mkdir -p ../build/asm
"$ANDLANG" emit-c --kernel src/main.and -o ../build/asm/asm.c
cp src/startup.asm ../build/asm/startup.asm
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    (cd ../build/asm && \
        wcc -0 -ox -os -ms -s -zl -zq -fo=asm.obj asm.c && \
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm && \
        wlink format dos com name ASM.COM file startup.obj,asm.obj \
            libpath "$OW/lib286/dos" lib clibs \
            option start=start,map=ASM.map,quiet)
else
    docker run --rm --platform linux/amd64 \
        -v "$PWD/../build/asm:/build" -v "$OW:/ow:ro" -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/ow PATH=/ow/binl:$PATH
        wcc -0 -ox -os -ms -s -zl -zq -fo=asm.obj asm.c
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm
        wlink format dos com name ASM.COM file startup.obj,asm.obj \
            libpath /ow/lib286/dos lib clibs \
            option start=start,map=ASM.map,quiet'
fi
bash ../tools/check-asm-footprint.sh --linked ../build/asm/ASM.COM ../build/asm/ASM.map
size=$(wc -c < ../build/asm/ASM.COM)
echo "ASM.COM: $size bytes"
if [ "$size" -gt 28672 ]; then
    echo "error: ASM.COM exceeds the 28672 byte budget" >&2
    exit 1
fi
sha256sum ../build/asm/ASM.COM
grep -E 'Entry point|Warning!|W1019' ../build/asm/ASM.map || true
