#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
: "${ANDLANG:=$root/andlang/target/debug/andlang}"
if [[ ! -x $ANDLANG ]]; then ANDLANG=andlang; fi
export ANDLANG
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-/tmp/andlang-cache}
set --
for name in EDLIN TRANS ASM HEX2BIN; do
    dir=$(echo "$name" | tr A-Z a-z)
    bash "$dir/build.sh"
    set -- "$@" "build/$dir/$name.COM" "$name"
done
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/work-new.img build/command/COMMAND.COM "$@"
bash tools/test-image-layout.sh build/work-new.img
mv build/work-new.img build/work.img
