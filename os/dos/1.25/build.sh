#!/bin/sh
# ./build.sh [export-directory] or ./build.sh --core (no work image or export).
# Produces:
#   build/dos125.exe     hosted EXE (default wcc/wlink, CRT startup)
#   build/dos125.com     bare-metal kernel: a DOS EXE (MZ) linked with
#                        src/kernel_startup.asm, wcc -s -zl, entry=start.
#                        The boot engine loads it, applies its MZ
#                        relocations, and jumps to the startup.
#   build/boot.bin       boot sector (nasm)
#   build/dos125_qemu.img  image with an empty COMMAND.COM
#   build/dos125.img     image with the standalone COMMAND.COM
#   build/command/COMMAND.COM
# No post-link patching: no tools/flatten.py, no opcode scanning.
set -eu
cd "$(dirname "$0")"
root=$(cd ../../../.. && pwd)
core=0
if [ "${1:-}" = --core ]; then
    [ "$#" -eq 1 ] || { echo "usage: $0 --core" >&2; exit 2; }
    core=1
    shift
fi
OUT=${1:-build}
mkdir -p build "$OUT"
dos_project=$PWD
. "$dos_project/tools/compiler.sh"
OW=${OW:-$root/dos-port}
# Keep the hosted DOS probes out of the production 64 KiB code segment.
sed "/^\/\/ HOSTED-BEGIN/,/^\/\/ HOSTED-END/d; s/^fn boot()/fn main()/" src/main.and > build/bare.and
emit_dos_c build/bare.and build/dos125.c

# Bare-metal link: wcc -0 -ox -os -ms -s -zl, startup first, entry=start,
# only the runtime helpers clibs provides (int86x, segread, division).
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    (cd build &&
        wcc -0 -ox -os -ms -s -zl -i="${WATCOM:-$OW}/h" -fo=dos125.obj -zq dos125.c &&
        cp ../src/kernel_startup.asm kernel_startup.asm &&
        wasm -0 -zcm=masm -fo=kernel_startup.obj kernel_startup.asm &&
        wlink sys dos name dos125.com file kernel_startup.obj,dos125.obj libpath "${WATCOM:-$OW}/lib286/dos" lib clibs option start=start,map=dos125_bm.map,quiet)
else
    docker run --rm --platform linux/amd64 -v "$PWD/build:/build" -v "$OW:/owt:ro" \
        -v "$PWD/src/kernel_startup.asm:/src/kernel_startup.asm:ro" \
        -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/owt PATH=/owt/binl:$PATH
        wcc -0 -ox -os -ms -s -zl -i=/owt/h -fo=dos125.obj -zq dos125.c
        cp /src/kernel_startup.asm kernel_startup.asm
        wasm -0 -zcm=masm -fo=kernel_startup.obj kernel_startup.asm
        wlink sys dos name dos125.com file kernel_startup.obj,dos125.obj libpath /owt/lib286/dos lib clibs option start=start,map=dos125_bm.map,quiet'
fi
perl tools/kernel-stack.pl build/dos125_bm.map
# Hosted probes use a separate compilation unit and CRT startup.
emit_dos_c src/main.and build/hosted.c
if command -v wcc >/dev/null 2>&1; then
    (cd build && wcc -ox -os -i="${WATCOM:-$OW}/h" -fo=dos125_hosted.obj -zq hosted.c &&
        wlink sys dos name dos125.exe file dos125_hosted.obj option quiet)
else
    docker run --rm --platform linux/amd64 -v "$PWD/build:/build" -v "$OW:/owt:ro" \
        -w /build ubuntu:22.04 bash -ec '
        export WATCOM=/owt PATH=/owt/binl:$PATH
        wcc -ox -os -i=/owt/h -fo=dos125_hosted.obj -zq hosted.c
        wlink sys dos name dos125.exe file dos125_hosted.obj option quiet'
fi
if command -v nasm >/dev/null 2>&1; then
    nasm -f bin -o build/boot.bin boot/boot.asm
else
    docker run --rm --platform linux/amd64 -v "$PWD:/ow" -w /ow qemutest:x86 \
        bash -ec 'nasm -f bin -o build/boot.bin boot/boot.asm'
fi
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/dos125_qemu.img
# Build the standalone COMMAND.COM, then make the standalone image
# with it installed. The kernel auto-loads it at boot; the resident
# shell remains the fallback for the empty COMMAND.COM in
# dos125_qemu.img. Build the standalone first so an export below
# cannot overwrite build/command/COMMAND.COM with a stale copy.
bash tools/build-command.sh
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/dos125.img build/command/COMMAND.COM
if [ "$core" -eq 1 ]; then
    echo "Core images built. No work image was built or updated."
    exit 0
fi
bash tools/build-work.sh
if [ "$(cd "$OUT" && pwd)" != "$PWD/build" ]; then
    cp build/dos125.c build/dos125_hosted.obj build/dos125.exe build/dos125.com build/boot.bin \
        build/dos125_qemu.img build/dos125.img build/work.img build/command/COMMAND.COM "$OUT/"
fi
