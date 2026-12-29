#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
dos_project=$PWD
. "$dos_project/tools/compiler.sh"
set --
for name in EDLIN TRANS ASM HEX2BIN; do
    dir=$(echo "$name" | tr A-Z a-z)
    bash "$dir/build.sh"
    set -- "$@" "build/$dir/$name.COM" "$name"
done
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin build/work-new.img build/command/COMMAND.COM "$@"
bash tools/test-image-layout.sh build/work-new.img
mv build/work-new.img build/work.img
