#!/bin/sh
# Build the pinned compiler without switching or updating the caller's checkout.
set -eu
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
src=${ANDLANG_ROOT:-$root/andlang}
out=${ANDLANG_DOS_TOOLS:-$PWD/build/toolchain}
rev=$(cat tools/andlang.rev)
case "$out" in /*) ;; *) echo "ANDLANG_DOS_TOOLS must be absolute" >&2; exit 1;; esac
if [ "$(git -C "$src" rev-parse HEAD)" != "$rev" ]; then
    echo "Set ANDLANG_ROOT to an andlang checkout at $rev. See README.md." >&2
    exit 1
fi
if ! git -C "$src" diff --quiet HEAD -- compiler bootstrap runtime std tools/bootstrap tools/dos ||
    [ -n "$(git -C "$src" ls-files --others --exclude-standard -- compiler bootstrap runtime std tools/dos)" ]; then
    echo "Use a clean toolchain checkout to reproduce the pinned build." >&2
    exit 1
fi
mkdir -p "$out"
rm -f "$out/andlang.rev"
sh "$src/tools/bootstrap" "$out" --verify
rustc --edition=2021 -O "$src/tools/dos/watcom.rs" -o "$out/watcom"
printf '%s\n' "$rev" > "$out/andlang.rev"
echo "Prepared $out at $rev"
