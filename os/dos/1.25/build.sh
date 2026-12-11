#!/bin/sh
# Build the DOS 1.25 kernel example and construct a bootable floppy image.
#
# The image is built from scratch every run and is NOT stored in the repo
# (see .gitignore). Requires:
#   - the andlang compiler binary (on PATH, or set ANDLANG)
#   - OpenWatcom wcc/wlink (on PATH, or set WATCOM; a Linux x86 build runs
#     under Docker with --platform linux/amd64)
#   - python3 (for tools/mkboot.py, which lays out the FAT12 image)
#
# Usage: ./build.sh [output-dir]
#   output-dir defaults to ./build
set -e
cd "$(dirname "$0")"

OUT="${1:-build}"
mkdir -p "$OUT"

ANDLANG="${ANDLANG:-andlang}"

# 1. Emit freestanding kernel C.
echo "==> andlang emit-c --kernel"
"$ANDLANG" emit-c --kernel . -o "$OUT/dos125.c"

# 2. Compile + link with OpenWatcom (16-bit real-mode DOS target).
echo "==> wcc + wlink"
if command -v wcc >/dev/null 2>&1; then
    ( cd "$OUT" && rm -f dos125.obj dos125.exe \
      && wcc -i="${WATCOM:-/ow}"/h -fo=dos125.obj -zq dos125.c \
      && wlink sys dos name dos125.exe file dos125.obj )
else
    # No local wcc: run OpenWatcom under Docker (linux/amd64). Mount this
    # directory as /ow and the OpenWatcom distribution as /owt.
    OW="${OW:-$PWD/../../../../../dos-port}"
    docker run --rm --platform linux/amd64 \
        -v "$PWD:/ow" -v "$OW:/owt" \
        ubuntu:22.04 bash -c '
            export WATCOM=/owt; export PATH=/owt/binl:$PATH
            cd /ow/build
            rm -f dos125.obj dos125.exe
            wcc -i=$WATCOM/h -fo=dos125.obj -zq dos125.c
            wlink sys dos name dos125.exe file dos125.obj
        ' < /dev/null
fi

# 3. Construct the bootable FAT12 floppy image from the kernel EXE.
echo "==> mkboot.py (bootable image)"
python3 tools/mkboot.py "$OUT/dos125.exe" "$OUT/dos125.img"

echo "built: $OUT/dos125.img"
echo "run:   dosbox $OUT/dos125.img   (or mount it in an emulator)"