#!/bin/bash
# Build the standalone AndLang TRANS.COM for MS-DOS 1.25.
# Run from anywhere; produces ../build/trans/TRANS.COM
# relative to this script's directory
# (os/dos/1.25/build/trans/TRANS.COM).
#
# The translator is a plain DOS COM: the generated C is compiled
# with OpenWatcom in the tiny (-0) model with stack checks
# disabled (-s) and no default library (-zl), then linked with
# `wlink format dos com` against clibs.lib for the runtime
# helpers it actually needs (int86x and the 32-bit division
# routines) but WITHOUT the C library startup. The C library
# startup (clibs cstart) assumes an EXE-style image; its
# segment relocations are invalid in a .COM (W1019) and it does
# not boot, so entry is provided by src/startup.asm: a small
# 8086 stub at ORG 100h that sets CS=DS=ES=SS and SP=0fffeh,
# calls main_, and terminates with INT 20h. The startup object
# is linked first and `option start=` pins the entry to it. The
# stub also defines `_cstart_` and `__acrtused`, the two marker
# symbols wcc emits for a unit defining `main`, so the linker
# never pulls the CRT startup object to satisfy them. No binary
# patches and no Python are involved.
#
# The zero-initialized static buffers land in a _BSS section in
# the map (emit-c emits [0; N] arrays as tentative definitions);
# the DOS loader zero-fills BSS, as it does for every other guest
# COM here, so no _BSS check is made. Budget: the translator's
# DGROUP (code plus the static buffers and message tables) fits
# in 48 KiB, so the link is held to 49152 bytes. startup.asm
# sets SP=0fffeh; the stack grows down from the top of the 64 KiB
# segment, well above the statics.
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
mkdir -p ../build/trans
"$ANDLANG" emit-c --kernel src/main.and -o ../build/trans/trans.c
cp src/startup.asm ../build/trans/startup.asm
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    (cd ../build/trans && \
        wcc -0 -ox -os -ms -s -zl -zq -fo=trans.obj trans.c && \
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm && \
        wlink format dos com name TRANS.COM file startup.obj,trans.obj \
            libpath "$OW/lib286/dos" lib clibs \
            option start=start,map=TRANS.map,quiet)
else
    docker run --rm --platform linux/amd64 \
        -v "$PWD/../build/trans:/build" -v "$OW:/ow:ro" -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/ow PATH=/ow/binl:$PATH
        wcc -0 -ox -os -ms -s -zl -zq -fo=trans.obj trans.c
        wasm -0 -zcm=masm -zq -fo=startup.obj startup.asm
        wlink format dos com name TRANS.COM file startup.obj,trans.obj \
            libpath /ow/lib286/dos lib clibs \
            option start=start,map=TRANS.map,quiet'
fi
size=$(wc -c < ../build/trans/TRANS.COM)
echo "TRANS.COM: $size bytes"
if [ "$size" -gt 49152 ]; then
    echo "error: TRANS.COM exceeds the 49152 byte budget" >&2
    exit 1
fi
sha256sum ../build/trans/TRANS.COM
grep -E 'Entry point|Warning!|W1019' ../build/trans/TRANS.map || true
